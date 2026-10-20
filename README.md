# LXR

This is a toolkit for setting up Elixir applications.

It's basically a collection of mix and mise tasks and usage rules.


## Usage


## Structure

```
lxr/
├── lib/
│   └── mix/tasks/ # Contains Igniter based mix tasks
│       └── lxr.install.ex
├── priv/
│   ├── templates/
│   ├── configs/
│   └── documentation/
│
├── usage-rules.md
├── usage-rules/
│   ├── ...
│   └── skills/
│
├── mise-tasks/
│   ├── new-elixir-dir
│   ├── new-elixir-project
│   └── lxr
│
└── bootstrap/
    └── install
```

## Installation

If [available in Hex](https://hex.pm/docs/publish), the package can be installed
by adding `lxr` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:lxr, "~> 0.1.0"}
  ]
end
```

Documentation can be generated with [ExDoc](https://github.com/elixir-lang/ex_doc)
and published on [HexDocs](https://hexdocs.pm). Once published, the docs can
be found at <https://hexdocs.pm/lxr>.
