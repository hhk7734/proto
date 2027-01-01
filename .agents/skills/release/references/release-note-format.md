# proto stable release notes

Write in English at CEFR B2 level. Use clear, direct language. Group related user-facing changes, highlight any `.proto` or language API changes, and link the relevant PRs. Replace placeholders with verified details and omit empty sections.

## Patch release

```markdown
Fixed {symptom} when {trigger}. {What now works}. ([#{number}]({pr_url}))
```

## Feature release

```markdown
{Main change and what it lets users do}.

## Features

- {New capability or language support}. ([#{number}]({pr_url}))

## Fixes

- {Problem users saw and what now happens}. ([#{number}]({pr_url}))
```

## Breaking changes

Place `Breaking Changes` right after the opening paragraph when any `.proto` schema, package path, or generated language API breaks compatibility. Explain what changed and how consumers should update their code. Omit this section when there are no breaking changes.

```markdown
## Breaking Changes

- {What changed} and {how consumers should update}. ([#{number}]({pr_url}))
```

## Install

End every stable release with the install snippet for the release tag.

````markdown
## Install

### Go

```sh
go get github.com/hhk7734/proto/gen/go@{tag}
```

### Python

```sh
pip install "git+https://github.com/hhk7734/proto.git@{tag}#subdirectory=gen/python"
```

### Rust

```toml
lproto = { git = "https://github.com/hhk7734/proto.git", tag = "{tag}" }
```

### TypeScript

```sh
npm install github:hhk7734/proto#gen/typescript/{tag}
```
````

## Complete example

````markdown
proto v0.5.0 adds Rust protobuf and gRPC support and lets JavaScript and TypeScript projects install `lproto` directly from a Git tag.

## Features

- Add Rust protobuf and gRPC generated crate under `gen/rust`. ([#2](https://github.com/hhk7734/proto/pull/2))
- Publish pre-built `lproto` TypeScript package artifacts to `gen/typescript/v0.5.0` tags. ([#4](https://github.com/hhk7734/proto/pull/4))

## Install

### Go

```sh
go get github.com/hhk7734/proto/gen/go@v0.5.0
```

### Python

```sh
pip install "git+https://github.com/hhk7734/proto.git@v0.5.0#subdirectory=gen/python"
```

### Rust

```toml
lproto = { git = "https://github.com/hhk7734/proto.git", tag = "v0.5.0" }
```

### TypeScript

```sh
npm install github:hhk7734/proto#gen/typescript/v0.5.0
```
````
