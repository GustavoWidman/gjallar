<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/GustavoWidman/gjallar/main/docs/img/horn-dark.webp">
  <img src="docs/img/horn-light.webp" width="880" alt="a carved horn with metal bands, drawn in characters. rings of sound leave its mouth">
</picture>

# gjallar

web push notifications from a rust server.

[![crates.io](https://img.shields.io/crates/v/gjallar?color=b4531a)](https://crates.io/crates/gjallar)
[![docs.rs](https://img.shields.io/docsrs/gjallar?color=5d6675)](https://docs.rs/gjallar)
[![license: mit](https://img.shields.io/badge/license-mit-5d6675)](LICENSE)

</div>

a browser gave your page a subscription, and you want to put a notification on that screen. gjallar takes the subscription, your message and your key, and builds the request that browser's push service accepts, whether it's apple's, google's, mozilla's or microsoft's. when the answer comes back, it tells you what to do with the subscription.

it has no http client of its own, so it fits any server, async or not. if you don't have one yet, the `client` feature adds a small blocking one:

```rust
use gjallar::{Client, Message, Notification, WebPush};

// once, when the server starts
let key = std::env::var("VAPID_KEY")?.parse()?;
let client = Client::new(WebPush::new(key, "mailto:ops@example.com")?);

// every time there's news. `stored` is the json the page sent you
let subscription = serde_json::from_str(&stored)?;
let message = Message::declarative(
    Notification::new("your order shipped", "https://shop.example.com/orders/1042")
        .body("it should arrive on thursday."),
)?;
client.send(&subscription, &message)?;
```

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/GustavoWidman/gjallar/main/docs/img/notification-dark.svg">
  <img src="docs/img/notification-light.svg" width="420" alt="a notification from shop.example.com. your order shipped. it should arrive on thursday.">
</picture>
</p>

named after gjallarhorn, the horn heimdall blows to tell every god at once that something happened. this one mostly tells phones.

## why

get one byte of the encryption wrong and the push service still answers `201`. it can't read the message, so it can't tell. the browser finds out later and drops the message, and nobody tells you.

the encryption is one rfc. signing the request is another, sending it is a third, and what the browser shows is a w3c draft. then the push services disagree about the details. the rfc says an expired subscription is a `404`, and apple answers `410`. apple explains a refusal under `reason`, and mozilla under `message`. apple also wants a contact in every token, and no more than one new token an hour.

gjallar does all of that for you, and its tests check the encryption byte for byte against the example in the rfc. [coeus](https://github.com/GustavoWidman/coeus) and [phoebe](https://github.com/GustavoWidman/phoebe) use it to reach my phone.

## what happens to a push

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/GustavoWidman/gjallar/main/docs/img/push-dark.svg">
  <img src="docs/img/push-light.svg" width="600" alt="the way of a push, between your server, the push service and the browser. the browser gives your server a subscription, once. your server sends the push service the message, sealed. the push service answers 201, or what's wrong. it keeps the message until the browser is online, and it can't read it. then it passes the message on, still sealed, and the browser opens it and shows it.">
</picture>
</p>

the browser picks the push service, and you don't need an account there. the subscription holds an address on it, and the two keys that seal a message for that one browser.

gjallar seals every message with a key it uses once, and signs the request so the push service knows who's sending. [docs/how-it-works.md](docs/how-it-works.md) has every step, with the sizes and the times.

## getting a subscription

first you need a key of your own, called a VAPID key. `VapidKey::generate()` makes one, and so does an example in this repository:

```bash
# the private half goes to the file, the public half to the screen
cargo run --example keygen > vapid.key
```

the private half stays on your server. the public half goes in your page, which asks the browser for a subscription and sends it to you:

```js
// when the page loads
navigator.serviceWorker.register("/service-worker.js");

// in a click handler. safari only asks for permission during a tap or a click
const registration = await navigator.serviceWorker.ready;
const subscription = await registration.pushManager.subscribe({
  userVisibleOnly: true,
  applicationServerKey: "<the public half>",
});
await fetch("/push/subscriptions", {
  method: "POST",
  body: JSON.stringify(subscription),
});
```

store that json however you like. `Subscription` reads it back and checks it: the address has to be `https`, and the keys have to be real keys. anything else is an `Error`, never a panic. it ignores other members, so you can keep a device name next to them.

## what the answer means

```rust
match client.send(&subscription, &message)? {
    Outcome::Delivered => {}
    Outcome::Gone { .. } => forget(&subscription),
    Outcome::RetryLater { after, .. } => println!("busy, wait {after:?}"),
    Outcome::Refused { status, reason } => eprintln!("{status}: {reason:?}"),
    _ => {}
}
```

| answer | outcome | what to do |
| --- | --- | --- |
| `2xx` | `Delivered` | nothing. the push service has it, and hands it over when the browser is online |
| `404`, `410` | `Gone` | delete the subscription. the user unsubscribed, or it expired |
| `408`, `429`, `5xx` | `RetryLater` | send it again later. `after` is the wait the push service asked for, if it did |
| anything else | `Refused` | fix something. `reason` is the push service's own explanation, if it gave one |

`Delivered` means the push service took the message. nobody tells you whether it was shown, or seen.

## declarative messages

`Message::declarative` writes the notification in a format the browser can show by itself. safari does since 18.4 on the iphone and 18.5 on the mac, and firefox since 162. none of your code runs in those browsers, so the notification shows even if your service worker is stale or broken, and a tap opens its link.

every other browser hands the same json to your service worker, which has to show it:

```js
// service-worker.js
self.addEventListener("push", (event) => {
  const { notification } = event.data.json();
  event.waitUntil(
    self.registration.showNotification(notification.title, {
      body: notification.body,
      tag: notification.tag,
      data: { navigate: notification.navigate },
    }),
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  event.waitUntil(clients.openWindow(event.notification.data.navigate));
});
```

if your service worker reads a format of its own, `Message::new` takes any bytes, up to 3993 of them.

three things decide how a message travels:

```rust
let message = Message::declarative(notification)?
    // drop it if the phone stays off for an hour. four weeks unless you say so
    .ttl(Duration::from_secs(3600))
    // deliver it right away, even on a low battery
    .urgency(Urgency::High)
    // replace an older one about the same order, if that one is still waiting
    .topic(Topic::digest("orders/1042"));
```

## sending to everyone

`client.send_all(&subscriptions, &message)` sends to many at once and gives you one result per subscription, in the same order.

it keeps up to 8 requests going, one thread each. a request gets 10 seconds and the whole call gets 30. a request that gets no answer, a `408`, a `429` or a `5xx` is tried once more, after the wait the push service asked for, or a second if it didn't ask. all four numbers have setters.

## with your own client

`WebPush::request` gives you an ordinary `http::Request<Vec<u8>>`, and `Outcome::classify` reads whatever comes back. this is all it takes with `reqwest`:

```rust
let request = push.request(&subscription, &message)?.try_into()?;
let response = http.execute(request).await?;
let (status, headers) = (response.status(), response.headers().clone());
let outcome = Outcome::classify(status, &headers, &response.bytes().await?);
```

building a request takes well under a millisecond, so you can do it on an async thread.

## trying it

```bash
# in your project. leave the feature out to bring your own http client
cargo add gjallar --features client
cargo add serde_json

# or from this repository: push to the subscriptions in a json file
GJALLAR_VAPID_KEY=$(cat vapid.key) cargo run --example send --features client -- \
    mailto:you@example.com subscriptions.json "hello" https://example.com/
```

```text
https://web.push.apple.com: refused (400 Bad Request): BadWebPushToken
```

that's what apple says to a subscription i made up. a real one says `delivered`. it needs rust 1.89 or later, and [docs.rs/gjallar](https://docs.rs/gjallar) covers the whole api.

## sharp edges

- **gjallar stores nothing.** a `Gone` subscription stays in your database until you delete it, and every send to it costs a request.
- **a new key orphans every subscription.** the browser ties each one to the key it was made with. apple answers the old ones with `403 VapidPkHashMismatch`, and every page has to subscribe again.
- **on an iphone, the site has to be on the home screen.** safari doesn't offer web push to a tab there.
- **safari can take the permission away if a push shows nothing.** a declarative message always shows. with `Message::new` or `Message::empty`, your service worker has to show something every time.
- **apple refuses a ttl of zero** with `400 BadTtl`.
- **strangers choose where you send.** a subscription is an address somebody posted to you, and your server sends a request there. gjallar insists on `https`, except on loopback, but it can't tell a push service from a machine on your own network. if anyone can subscribe, check `subscription.origin()` before you store it.
- **slow push services hold up the rest.** eight requests that get no answer take up all eight threads, and the subscriptions behind them can come back as `Error::Deadline` without being tried. send those again.
- **a retry can show twice.** if the answer gets lost on the way, the client sends the message again. give the notification a `tag` and the second one replaces the first.
- **the client blocks.** from async code, call it inside `spawn_blocking`, or bring your own.
- **the client needs a c compiler.** the core is all rust, but the client's tls builds some c.
- **an endpoint is a secret.** it leads to one person's browser, and together with your key it's all anyone needs to push there. keep it out of your logs. `Subscription` prints only the origin in its `Debug`.

## file structure

```text
.
├── .github/              # the checks on every pull request, and the release
├── flake.nix             # the package, the checks and a dev shell
├── nix/package.nix       # the tests, clippy, rustdoc, rustfmt and what goes in the crate
├── docs/
│   ├── how-it-works.md   # the sealing, the signing and the retries
│   └── pictures.py       # draws the notification and the diagram on this page
├── examples/
│   ├── keygen.rs         # makes a key
│   └── send.rs           # pushes to the subscriptions in a json file
├── src/
│   ├── lib.rs            # the crate docs and the public api
│   ├── subscription.rs   # what the page sent, parsed and checked
│   ├── vapid.rs          # the key, and the tokens it signs
│   ├── ece.rs            # the encryption, both ways
│   ├── base64url.rs      # how keys travel as text
│   ├── message.rs        # the payload, ttl, urgency and topic
│   ├── declarative.rs    # the declarative json
│   ├── push.rs           # puts the request together
│   ├── outcome.rs        # what the answer means
│   ├── client.rs         # the blocking client
│   ├── error.rs          # what can go wrong before an answer
│   └── receiver.rs       # plays the browser in tests
└── tests/
    ├── common/           # checks the signature the way a push service does
    ├── request.rs        # the core from end to end, no network
    └── client.rs         # the client against a fake push service
```

## releases

`main` only changes through pull requests, and each one runs every check on x86-64 linux, arm linux and an apple silicon mac. commits are conventional commits with a scope, like `fix(client): keep the deadline`. a pull request also raises the version in `Cargo.toml` and `Cargo.lock`, unless it's labeled `no-release`.

when a new version lands on `main`, ci publishes it to crates.io and tags the release.

## hacking on it

```bash
nix develop                   # the toolchain
cargo test                    # the core
cargo test --features client  # and the client
nix flake check               # what ci runs, rust 1.89 included
```

the tests never talk to a real push service. `Receiver` plays the browser: it makes a subscription for any address, and opens what arrives there. it's public, so your own tests can use it too.

---

heimdall waits for ragnarök to blow his horn. you only need something to happen.
