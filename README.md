<div align="center">

# Better Tern

**A few things that make [Tern](https://stencil.so/tern) nicer to work in**

Commit messages written by your agent, tidy tabs, files on the right, and all of it in your language.

![Tern plugin](https://img.shields.io/badge/Tern-plugin-6d4aff?style=flat-square)
![43 languages](https://img.shields.io/badge/languages-43-4f5bd5?style=flat-square)
![Agents: omp, agy, Claude, Codex, Kimi](https://img.shields.io/badge/agents-omp%20%C2%B7%20agy%20%C2%B7%20Claude%20%C2%B7%20Codex%20%C2%B7%20Kimi-1f7a99?style=flat-square)
![Luau](https://img.shields.io/badge/Luau-00A2FF?style=flat-square&logo=luau&logoColor=white)
![Tested on Windows](https://img.shields.io/badge/tested%20on-Windows-1e9980?style=flat-square)
[![MIT license](https://img.shields.io/badge/license-MIT-6b7280?style=flat-square)](LICENSE)

<img src="docs/hero.webp" alt="Tern with Better Tern: grouped tabs, an agent, code, the commit button and the Files pane on the right" width="100%">

</div>

## Features

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/commit.webp" alt="The commit button, a message written by the agent, the files to tick and the push notification">
<h3>Commits</h3>
<p>Tick the files, then commit and push from the toolbar. Leave the message empty and the agent in that tab writes one. Don’t like it? Have it rewritten, by another agent if you want.</p>
</td>
<td width="50%" valign="top">
<img src="docs/projects.webp" alt="The dialog for adding a project">
<h3>Projects</h3>
<p>Tabs sort themselves by project after <code>cd</code>. Start a new one, open a folder or clone a repository, right in the agent you pick.</p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/settings.webp" alt="The settings dialog">
<h3>Settings</h3>
<p>Default agent, commit language, commits without a push, the Files pane on the right. It’s all in one dialog.</p>
</td>
<td width="50%" valign="top">
<img src="docs/languages.webp" alt="The same dialog in six languages">
<h3>43 languages</h3>
<p>As many as Tern itself. The plugin follows Tern’s language and switches along with it.</p>
</td>
</tr>
</table>

## Install

```sh
tern plugin install github.com/sa413x/better-tern
```

You need `git`, and `gh` signed in with `gh auth login` for GitHub repositories.

`Ctrl+Shift+U` adds a project, the other commands are in the palette. The arrow beside the commit button
has the rest: commit without a push, pull, undo the last commit while it isn’t pushed, a pull request when
you’re on a branch, and the settings.

Once a day the plugin looks on GitHub for a new version and tells you about it. Update from the same menu,
or run the install command with `--force`. Your settings stay either way.

> [!WARNING]
> agy runs without permission prompts by default: it edits files and runs commands on its own, also after Tern restarts.
> You can turn this off in the settings.

<details>
<summary><b>All settings</b></summary>

| Setting | Default |
| --- | --- |
| Folder for new projects | where most of your projects are |
| Agent for new projects | omp |
| Run agy without asking for permission | on |
| Sort tabs into projects automatically | on |
| Who writes a message left empty | the tab’s agent, or omp without one |
| Commit message language | as in recent commits |
| Conventional Commits | off |
| Add details below the subject | on |
| Show the message before committing | on |
| Push right after a commit | on |
| Files pane on the right | off |
| Look for new versions | on |

omp writes with the model of its `commit` role, or `smol` when there’s none.

If something is already staged, only that starts out with a tick, otherwise every file does. New commits on the
server show up as often as Tern’s own `git.auto_fetch_minutes` says, and your commits go on top of them. Locked sessions keep
their tabs.

</details>

<details>
<summary><b>Development and translations</b></summary>

Link the repository instead of installing a copy, and Tern reloads the plugin on every save:

```sh
tern plugin remove better-tern
tern plugin link .
```

The scenarios in `tests/` make real commits in a throwaway repository and check them with git. They need
Windows, as they talk to PowerShell. Run them from the repository’s folder:

```sh
tern plugin test .
```

The texts are in `locales/<language>.toml`, with `en.toml` as the source. Anything missing from a
language shows in English.

</details>

<details>
<summary><b>A tip for omp</b></summary>

To make `omp` start a new chat instead of resuming the last one:

```sh
omp config set autoResume false
```

</details>

## License

[MIT](LICENSE). This is an unofficial plugin, not affiliated with the makers of Tern.
