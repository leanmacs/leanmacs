The *conversation view* renders each message through `renderDocument`, as the [ACP](https://agentclientprotocol.com) session streams it.

```rust
fn shown(text: &str) -> String {
    text.to_owned()
}
```

| Step | Result |
|---|---|
| parse | layers |
| render | pieces |
