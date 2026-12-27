# how a push goes out

this is what gjallar does between your message and the push service's answer, in order. [the readme](../readme.md) has the short version, and [docs.rs](https://docs.rs/gjallar) has the api.

## reading the subscription

`Subscription` parses what `PushSubscription.toJSON()` gave the page, and refuses anything a push service couldn't use:

- **the endpoint** is an absolute `https` url with no user or password in it. plain `http` works for `localhost` and loopback addresses only, so a test can run a fake push service.
- **`p256dh`** is 65 bytes that lie on the P-256 curve. it's the browser's public key.
- **`auth`** is 16 bytes. it's a secret the browser shares with you and not with the push service.

both keys are base64url. padding and the standard alphabet's `+` and `/` are fine too, since some databases store them that way.

## sealing the message

this is [rfc 8291](https://www.rfc-editor.org/rfc/rfc8291), with the `aes128gcm` format of [rfc 8188](https://www.rfc-editor.org/rfc/rfc8188). for every request, gjallar:

1. makes a new P-256 key and a 16-byte salt, both used once.
2. combines that key with the browser's `p256dh` (ECDH), mixes in `auth` and the salt (HKDF with SHA-256), and gets an AES key and a nonce out of it.
3. encrypts the payload with AES-128-GCM.
4. puts the salt and the one-time public key in front, so the browser can work out the same AES key.

the push service sees the size of the message and nothing else. the whole body has to fit in 4096 bytes. 103 of them are the header, the padding mark and the tag, so a message holds at most 3993. a longer one is `Error::PayloadTooLarge` before anything is sent.

a message with no payload skips all of this and goes out with an empty body.

## signing the request

this is [rfc 8292](https://www.rfc-editor.org/rfc/rfc8292), called VAPID. the `authorization` header carries a small token signed with your key (a JWT, with ES256), and the public half to check it with. the token says:

| claim | what it holds |
| --- | --- |
| `aud` | the push service it's for, like `https://web.push.apple.com` |
| `exp` | when it runs out. 12 hours ahead, or what you gave `token_validity`, up to 24 |
| `sub` | how to reach you: the `mailto:` or `https:` address you gave `WebPush::new` |

one token works for every subscription at the same push service, so gjallar keeps it and makes a new one an hour before it runs out. apple asks for no more than one new token an hour. that's why you should keep one `WebPush` or `Client` around, and not make one per message.

## the request

this is the whole thing for the notification on the readme's front page, with `.urgency(Urgency::High)` added:

```text
POST https://push.example.com/send/abc
ttl: 2419200
authorization: vapid t=<the token>, k=<your public key>
urgency: high
content-encoding: aes128gcm
content-type: application/octet-stream
content-length: 255
```

`ttl`, `urgency` and `topic` come from [rfc 8030](https://www.rfc-editor.org/rfc/rfc8030):

- **`ttl`** is how many seconds the push service keeps the message for a browser that's offline. the default is 2419200, which is four weeks, the longest google keeps one.
- **`urgency`** tells the phone how much battery the message is worth. there are four: `VeryLow`, `Low`, `Normal` and `High`.
- **`topic`** names the message. a newer one with the same topic replaces it, as long as it's still waiting for the browser. a topic is at most 32 characters, and `Topic::digest` makes one out of any text.

a topic works at the push service, before the message is delivered. a notification's `tag` works on the phone, after.

## reading the answer

`Outcome::classify` looks at the status first. it only reads the body of a refusal, to find the reason: apple's `reason`, mozilla's `message`, the message inside google's `error`, or the first 200 characters of plain text.

`RetryLater` carries the `retry-after` header when there is one, given in seconds or as a date.

## how the client sends

`Client` does all of the above over `ureq` and rustls, and tries a failed request again:

| | default | setter |
| --- | --- | --- |
| one request, connecting included | 10 seconds | `timeout` |
| a whole `send` or `send_all` | 30 seconds | `deadline` |
| tries after the first one | 1 | `retries` |
| requests at the same time | 8 | `concurrency` |

- it tries again after a `408`, a `429`, a `5xx`, or a request that never got an answer. every try is sealed again with a new key.
- it waits for as long as `retry-after` says, or a second without one. if that wait would end after the deadline, it gives up and hands you the last answer.
- a subscription whose turn never came before the deadline is `Error::Deadline`.
- it never follows a redirect. that would send the message somewhere the subscription never named.
