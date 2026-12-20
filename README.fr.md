# flagwhisper

> Un murmure sous la ligne de commande : pendant que vous tapez, il vous dit ce que fait l'option ou la commande sous le curseur — directement depuis vos pages `man` locales.

🇬🇧 [English README](README.md)

```
❯ tar -xzvf archive.tgz
  z → Filter the archive through gzip
```

* **zsh pur.** Aucune dépendance, aucun appel réseau, rien à compiler (`man`, `sed` et `awk`, déjà présents, font le travail).
* **Guide mot après mot, pour toute commande.** `docker ␣` liste les sous-commandes avec leur description, `docker c` réduit la liste, `docker compose up -` ne liste que les options de `up`. Les options déjà écrites (`-d`, donc `--detach`) quittent la liste.
* **Choix au clavier :** `↓` ou `Tab` entre dans la liste, `Entrée` écrit le choix sans lancer la commande ([détails](#choisir-dans-la-liste)).
* **Cherche aussi dans les descriptions :** `pacman --cache` montre `--cachedir`, puis toutes les options dont la description parle de « cache », mot surligné. À partir de 3 lettres, pour les options et les sous-commandes (`docker registr` → `login`, `pull`, `push`…).
* **Ne liste que ce qui va ensemble :** quand le man dit à quelle opération sert une option, `pacman --clean ␣` répond `--clean : à utiliser avec -S` et retire les options des autres opérations (pacman, yay, paru… — la plupart des mans ne le disent pas).
* **Signale les doublons :** `cp -aRa` → `⚠ a : déjà utilisé dans cette commande`, synonymes compris (`cp -rR`). Pas d'alerte quand répéter a un sens : options à valeur (`curl -H … -H …`) ou documentées comme répétables (`ssh -vvv`, `pacman -Syy`).
* **Portable :** testé sous Docker sur Debian, Ubuntu, Fedora, openSUSE, Arch et Alpine (`tests/docker.sh`) ; macOS/BSD prévus mais non testés.
* **Pas encore installée ?** Une commande absente est reliée à son paquet via les bases de paquets locales (pacman, apt-file, dnf, zypper, apk, xbps, brew, pkg), jamais via le réseau.
* **Dit ce qui ne va pas :** option inconnue → `✗` rouge ; commande inconnue → `✗ foo : commande introuvable` ; pas de documentation → avis gris (à couper avec `FW_QUIET=1`).
* **Comprend le contexte :** préfixes `sudo`/`env`/`doas`, sous-commandes (`git commit` → `man git-commit`), opérations à la `pacman` (`-S`, `-Q`…), options longues (`--color=auto`), mots à un seul tiret (`find -name`).
* **Ne bloque jamais la frappe.** Au premier survol d'une commande, un processus détaché apprend sa page de man ; le message apparaît tout seul quand c'est prêt (`zle -F`).
* **Multilingue :** interface et parseur en anglais, français, espagnol, allemand, italien, portugais, japonais, chinois et russe.
* **Compatible** `zsh-autosuggestions`, `zsh-syntax-highlighting`, Powerlevel10k, Starship et fzf-tab (tous essayés par l'auteur).

## Installation

zsh ≥ 5.3 (développé et testé sur 5.9) et un `man` fonctionnel.

<details open><summary><b>Manuelle</b></summary>

```zsh
git clone https://github.com/Inobak/flagwhisper ~/.local/share/flagwhisper
echo 'source ~/.local/share/flagwhisper/flagwhisper.plugin.zsh' >> ~/.zshrc
```
</details>

<details><summary><b>oh-my-zsh</b></summary>

```zsh
git clone https://github.com/Inobak/flagwhisper ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/flagwhisper
# puis dans ~/.zshrc :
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

> À charger **après** `zsh-autosuggestions` et votre plugin de coloration syntaxique s'ils sont utilisés (l'ordre inverse fonctionne aussi).

## Choisir dans la liste

| Touche | Effet |
|---|---|
| `↓` | Entre dans la liste. Pendant que vous parcourez l'historique, `↓` garde son rôle habituel. |
| `Tab` | Entre dans la liste si le mot commence par `-` ou si une sous-commande est attendue ; si un seul nom correspond, il est écrit aussitôt. Sinon, votre complétion habituelle (`cp ` + `Tab` complète toujours les fichiers). |
| `↑` `↓` `Tab` `Maj-Tab` | Se déplace dans la liste, qui défile. `↑` sur la première ligne la quitte. |
| `Entrée` | Écrit l'option ou la sous-commande choisie. **La ligne n'est pas exécutée.** Après `-a`, choisir `-v` donne `-av`. |
| `Échap` | Quitte la liste sans toucher à la ligne. |
| toute autre touche | Quitte la liste et fait ce qu'elle fait d'habitude. |

`Tab` et `↓` sont enveloppées, pas remplacées : fzf-tab, history-substring-search et les autres continuent de marcher. `FW_KEYS=0` laisse ces deux touches tranquilles.

## Réglages

À définir **avant** de charger le plugin.

| Variable | Défaut | Rôle |
|---|---|---|
| `FW_STYLE` | `color` | `color` : message en couleur sous la ligne de commande (erreurs en rouge). `plain` : ligne de message zle sans couleur. |
| `FW_LANG` | selon `$LANG` | Langue de l'interface : `en fr es de it pt ja zh ru`. |
| `FW_HELP` | `0` | `1` : lit aussi `cmd --help` (**exécute la commande**, délai de 2 s) sans page de man, ou pour compléter les sous-commandes d'un programme qui en a (`docker compose` est un plugin sans man). Idem pour `cmd sous-cmd --help`, seulement pour des sous-commandes connues. |
| `FW_QUIET` | `0` | `1` : n'affiche jamais l'avis gris « pas de page de man pour … » (erreurs et suggestions restent). |
| `FW_MAXLIST` | *(vide)* | Nombre maximal de lignes de la liste. Par défaut elle remplit l'écran sans cacher le prompt ; `… +N` indique ce qui reste. |
| `FW_KEYS` | `1` | `0` : pas de sélection dans la liste, `Tab` et `↓` ne sont pas modifiées. |
| `FW_SYNC` | `0` | `1` : construit les caches de façon synchrone au lieu d'en arrière-plan. |
| `FW_CACHE` | `~/.cache/flagwhisper` | Dossier du cache (`v2/<page>.tsv`). |
| `FW_DEBUG` | `0` | `1` : journal dans `$FW_CACHE/debug.log`. |
| `FW_C_FLAG` `FW_C_CMD` `FW_C_ARROW` `FW_C_DESC` `FW_C_WARN` `FW_C_ERR` `FW_C_HINT` `FW_C_SEL` `FW_C_MATCH` | bleu, cyan, gris, gris, orange, rouge, gris, inversé, jaune | Couleurs (style `color`), syntaxe `region_highlight` de zsh. |
| `FW_ICON_ERR` `FW_ICON_WARN` `FW_ICON_HINT` `FW_ICON_INFO` `FW_ICON_SEL` `FW_ARROW` | `✗` `⚠` `›` `ℹ` `❯` `→` | Symboles — les emoji marchent : `FW_ICON_ERR=❌ FW_ICON_WARN=⚠️ FW_ARROW=➜`. |

Commandes : `flagwhisper-clear` (vide le cache, par exemple après une mise à jour de paquet), `flagwhisper-lang xx`, et `flagwhisper-debug "pacman -Syu" 10` (montre ce que le plugin voit au caractère 10).

Les ligatures (`->`, `=>`…) dépendent de la police du terminal, pas du plugin.

## Ajouter une langue

Copiez `lang/en.zsh` en `lang/xx.zsh` et traduisez les phrases. Les pages de man d'autres langues sont aussi analysées (titres `NOM`, `NOMBRE`, `BEZEICHNUNG`, `ИМЯ`, `名前`, `名称`… ; points et tirets CJK). Pour ajouter un titre de section, étendez `NAMERE` dans `flagwhisper.awk`.

## Tests

```zsh
zsh tests/run.zsh
```

Parseur sur des pages de man en six langues, choix de la langue, et un vrai zsh interactif dans un pseudo-terminal (`zsh/zpty`) : frappe, Backspace, options inconnues, sous-commandes, choix dans la liste, apprentissage en arrière-plan et, si présent, `zsh-autosuggestions` dans les deux styles. Définissez `ZSH_AUTOSUGGEST_FILE` si le vôtre est installé ailleurs.

## Crédits

Inspiré de [Shellock](https://github.com/ibehnam/shellock) par ibehnam (MIT), qui fait la même chose pour fish avec un script Python. flagwhisper est une implémentation zsh indépendante et ne reprend rien de son code.

## Licence

[MIT](LICENSE)
