# LXR Vision

The original idea dump for LXR, kept as written (2026-12-15). The plan built
from it, and the decisions made since, are in [`roadmap.md`](roadmap.md).

---

What i want this repo to be is a collection of tasks, helpers, agent skill and rules
that i use in my elixir projects - mostly around project setup and quality tooling.

The idea is not only to simplify the setup of projects but also to have a place
to codify what a project should contain and how it should be set up.

I have mise tasks in /home/vt/.config/mise
that are used via mise run lxr and create a directory and elixir project

My usual directory structure is to have an outer directory that already contains
a mise.toml and the actual elixir project dir.

The outer directory can contain files that don't go into the project repository,
for example jj workspaces or meta content.

So this is how i imagine this LXR project to be used:

It should contain the mise tasks to create a new elixir project.
It should include a shell script to install LXR.
Installing lxr should probably only mean to add the repo to the mise task discovery:

https://mise.jdx.dev/tasks/task-discovery.html#include-task-files-and-directories
https://mise.jdx.dev/tasks/task-discovery.html#remote-git-includes

This should make it possible to run commands like:

`mise run lxr new-project-name --elixir "1.20.5-otp-29" --erlang "29.1.2"`
`mise run lxr new-phoenix-project-name --phx true --extra "live_debugger,tidewave"`

Later i would like to add something like a cli wizard that offers the options of
the installer on the Ash website (https://ash-hq.org/installer/)

See:
https://github.com/ash-project/ash_hq/blob/main/static/js/installer.js
https://github.com/ash-project/ash_hq/blob/main/static/js/installer-command.js

This might be run like this
`mise run lxr.ash new-ash-project-name`
and step through the options and then create the project.

Every project created with lxr should contain the lxr dependency.

This means that

- usage rules from the lxr repo are automatically integrated
- mix tasks from the lxr repo are available

This makes this repo a place to collect my agent skills or rules for my Elixir projects.
Recurring tasks can be added here as igniter/mix tasks and then get executed in the context of the actual project.


This should give us tasks like

`mix lxr.setup` or `mix lxr.`

See also a note with thoughts about a pheonix baseline:
/home/vt/pkms/pkms/Software/Phoenix/New Project Baseline.md

I want igniter tasks that can:

Install Sobelow and change mix.ex to run sobelow in `mix precommit`
https://hex.pm/packages/sobelow

Install ex_doc, configure docs building and add to `mix precommit`
See: /home/vt/projects/ssg/ssg/mix.exs

Configure Six with 100% coverage, a have a fork with a igniter installer:
https://github.com/kioopi/six/tree/six.install

Install and configure vibe_kit.

Install and configure ex_crap
https://github.com/germsvel/ex_crap


Install and configure burnish
https://github.com/QuinnWilton/burnish

Install and configure argus
https://github.com/QuinnWilton/argus

There should be an igniter tasks that runs all the setup and quality tooling
related tasks.

I would like to have a setup for a devcontainer to run agents.
This should integrate well with herdr.
I like what Peter Ullrich has done here:
https://pushin.eu/pjullrich/devcontainer/
But i prefer mise over make.

There should be a task or tasks to setup 

I want my projects to adhere to some standards. Ideally these should be enforced
by tooling and supported by agent rules and skills.

Classic TDD
https://github.com/zorn/dotfiles/tree/main/claude/skills/tdd/

Development should be done in small iterations.
In case of an Ash/Phoenix project the UI and core work should be split.
First comes the core/domain work and is verified with tests and potentially in
iex.

Every public function needs a doc.
Every public module needs a moduledoc.
Modules that are not part of the public API still need moduledocs. 
They can be excluded from the documentation in mix.exs


Up to date dependencies
https://mikezornek.com/posts/2026/8/elixir-dependency-update-skill/
https://github.com/zorn/dotfiles/tree/main/claude/skills/elixir-deps-update

ADRs for all important decisions:
https://github.com/zorn/dotfiles/tree/main/claude/skills/adr

I like a lot of the skills that mike zornek writes.
An idea would be to add a mise task that install them.
https://mikezornek.com/posts/2026/12/ai-workflow-notes/

I use jujutsu vcs for my projects.
Here is a skill that should be installed.
https://github.com/danverbraganza/jujutsu-skill

## Later additions

- Deployments using Xamal: https://github.com/dmkenney/xamal
- Setup for CI/CD tasks/pipelines. This could be mise tasks as well that can
  then be wrapped in github or gitlab actions.
- After all that: tasks for instrumentation, analytics, or integrating with
  other tools.
- The devcontainer should probably be its own project that gets used or
  installed by lxr, to keep lxr's responsibilities tighter.
