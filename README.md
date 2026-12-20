# flagwhisper

> A whisper under your command line: as you type, it tells you what the option or command under the cursor does — straight from your local `man` pages.

🇫🇷 [Lisez-moi en français](README.fr.md)

```
❯ tar -xzvf archive.tgz
  z → Filter the archive through gzip
```

```
❯ git commit -am
  m → Use the given message as the commit message
```

* **Pure zsh.** No dependency, no network call, nothing to compile. (`man`, `sed` and `awk` — already on your machine — do the reading.)
* **Guides you word after word, for any command.** `docker ␣` lists the sub-commands with their description, `docker c` narrows the list, `docker compose up -` lists the options of `up` only. Options already written (`-d`, hence `--detach`) leave the list.
* **Choose with the keyboard:** `↓` or `Tab` enters the list, `Enter` writes the choice without running the line ([details](#choosing-in-the-list)).
* **Searches the descriptions too:** `pacman --cache` shows `--cachedir`, then every option whose description mentions “cache”, with the word highlighted. From 3 letters on, for options and sub-commands (`docker registr` → `login`, `pull`, `push`…).
* **Only lists what fits:** when the man page says which operation an option is for, `pacman --clean ␣` answers `--clean: use it with -S` and drops the options of the other operations (pacman, yay, paru… — most man pages do not say it).
* **Warns about duplicates:** `cp -aRa` → `⚠ a: already used in this command`, spellings of the same option included (`cp -rR`). No warning where repeating makes sense: options that take a value (`curl -H … -H …`) or documented as repeatable (`ssh -vvv`, `pacman -Syy`).
* **Portable:** tested in Docker on Debian, Ubuntu, Fedora, openSUSE, Arch and Alpine (`tests/docker.sh`); macOS/BSD paths are written for but untested.
* **Not installed yet?** Commands that are missing are matched to their package through the local package databases (pacman, apt-file, dnf, zypper, apk, xbps, brew, pkg), never the network.
* **Tells you what is wrong:** unknown option → red `✗`; unknown command → `✗ foo: command not found`; no documentation → a grey notice (silence it with `FW_QUIET=1`).
* **Understands context:** `sudo`/`env`/`doas` prefixes, sub-commands (`git commit` → `man git-commit`), `pacman`-style operations (`-S`, `-Q`…), long options (`--color=auto`), single-dash words (`find -name`).
* **Never blocks typing.** The first time you hover a command, a detached process learns its man page; the message appears by itself when it is ready (`zle -F`).
* **Multilingual:** the interface and the parser speak English, French, Spanish, German, Italian, Portuguese, Japanese, Chinese and Russian.
* **Plays well with** `zsh-autosuggestions`, `zsh-syntax-highlighting`, Powerlevel10k, Starship and fzf-tab (all exercised by the author).

## Install

Requires zsh ≥ 5.3 (developed and tested on 5.9) and a working `man`.

<details open><summary><b>Manual</b></summary>

```zsh
git clone https://github.com/Inobak/flagwhisper ~/.local/share/flagwhisper
echo 'source ~/.local/share/flagwhisper/flagwhisper.plugin.zsh' >> ~/.zshrc
```
</details>

<details><summary><b>oh-my-zsh</b></summary>

```zsh
git clone https://github.com/Inobak/flagwhisper ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/flagwhisper
# then in ~/.zshrc:
plugins=(... flagwhisper)
```
</details>

<details><summary><b>zinit</b></summary>

```zsh
zinit light Inobak/flagwhisper
```
</details>

<details><summary><b>antidote</b></summary>

```zsh
# ~/.zsh_plugins.txt
Inobak/flagwhisper
```
</details>

> Load it **after** `zsh-autosuggestions` and your syntax-highlighting plugin if you use them (it also works the other way round).

## Choosing in the list

| Key | Effect |
|---|---|
| `↓` | Enter the list. While you are browsing the history, `↓` keeps its usual job. |
| `Tab` | Enter the list when the word starts with `-` or a sub-command is expected; a single name that matches is written at once. Otherwise your usual completion runs (`cp ` + `Tab` still completes files). |
| `↑` `↓` `Tab` `Shift-Tab` | Move in the list; it scrolls. `↑` on the first row leaves it. |
| `Enter` | Write the selected option or sub-command. **The line is not run.** After `-a`, choosing `-v` gives `-av`. |
| `Esc` | Leave the list, the line is untouched. |
| any other key | Leave the list and do what it normally does. |

`Tab` and `↓` are wrapped, not replaced: fzf-tab, history-substring-search and the like keep working. `FW_KEYS=0` leaves both keys alone.

## Settings

Set them **before** loading the plugin.

| Variable | Default | Meaning |
|---|---|---|
| `FW_STYLE` | `color` | `color`: coloured message under the command line (errors in red). `plain`: uncoloured zle message line. |
| `FW_LANG` | from `$LANG` | Interface language: `en fr es de it pt ja zh ru`. |
| `FW_HELP` | `0` | `1`: also read `cmd --help` (**runs the command**, 2 s timeout) when there is no man page, or to complete the sub-commands of a program that has some (`docker compose` is a plugin without a man page). Same for `cmd sub --help`, only for known sub-commands. |
| `FW_QUIET` | `0` | `1`: never print the grey "no man page for …" notice (errors and suggestions stay). |
| `FW_MAXLIST` | *(empty)* | Maximum rows in the list. By default it fills the screen without hiding the prompt; `… +N` says how many are left. |
| `FW_KEYS` | `1` | `0`: no selection in the list, `Tab` and `↓` are left alone. |
| `FW_SYNC` | `0` | `1`: build caches synchronously instead of in the background. |
| `FW_CACHE` | `~/.cache/flagwhisper` | Cache directory (`v2/<page>.tsv`). |
| `FW_DEBUG` | `0` | `1`: log to `$FW_CACHE/debug.log`. |
| `FW_C_FLAG` `FW_C_CMD` `FW_C_ARROW` `FW_C_DESC` `FW_C_WARN` `FW_C_ERR` `FW_C_HINT` `FW_C_SEL` `FW_C_MATCH` | blue, cyan, grey, grey, orange, red, grey, reversed, yellow | Colours (`color` style), zsh `region_highlight` syntax. |
| `FW_ICON_ERR` `FW_ICON_WARN` `FW_ICON_HINT` `FW_ICON_INFO` `FW_ICON_SEL` `FW_ARROW` | `✗` `⚠` `›` `ℹ` `❯` `→` | Symbols — emoji work: `FW_ICON_ERR=❌ FW_ICON_WARN=⚠️ FW_ARROW=➜`. |

Commands: `flagwhisper-clear` (empty the cache, e.g. after upgrading a package), `flagwhisper-lang xx`, and `flagwhisper-debug "pacman -Syu" 10` (shows what the plugin sees at character 10).

Ligatures (`->`, `=>`…) depend on your terminal font, not on the plugin.

## Adding a language

Copy `lang/en.zsh` to `lang/xx.zsh` and translate the strings. Man pages in other languages are parsed too (section titles such as `NOM`, `NOMBRE`, `BEZEICHNUNG`, `ИМЯ`, `名前`, `名称`…; CJK full stops and dashes). To add a section title, extend `NAMERE` in `flagwhisper.awk`.

## How it works

`flagwhisper.awk` turns a man page into `key<US>section<US>description<US>flags<US>group` lines (cached in `~/.cache/flagwhisper/v2/<page>.tsv`). A ZLE hook (`line-pre-redraw`) finds the word under the cursor, resolves the real command and sub-command, looks the key up, and shows the result with `zle -M` (plain) or `POSTDISPLAY` (color).

Compatibility notes for `color` with `zsh-autosuggestions`: every autosuggestions widget ends with `zle -R`, which prevents a later `line-pre-redraw` hook from drawing anything in `POSTDISPLAY`. flagwhisper therefore renders just before that call and removes its own text if a suggestion is accepted. See the comments in `flagwhisper.plugin.zsh`.

## Tests

```zsh
zsh tests/run.zsh
```

Runs the parser against man-page fixtures in six languages, the language selection, and a real interactive zsh inside a pseudo-terminal (`zsh/zpty`): typing, Backspace, unknown options, sub-commands, choosing in the list, background learning, and — if installed — `zsh-autosuggestions` in both styles. Set `ZSH_AUTOSUGGEST_FILE` if yours lives in a non-standard place.

## Credits

Inspired by [Shellock](https://github.com/ibehnam/shellock) by ibehnam (MIT), which does the same for fish with a Python helper. flagwhisper is an independent zsh implementation and shares no code with it.

## License

[MIT](LICENSE)
