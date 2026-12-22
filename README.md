# DuckyXmode

Ducky One 2 SF : firmware personnalisé avec détection Windows/Mac, et app macOS pour les alertes lumineuses.

> Pour le **Ducky One 2 SF RGB, référence DKON1967ST, disposition ISO** uniquement. Projet non officiel, à tes risques.

## Contenu

| Dossier | Contenu |
|---|---|
| `firmware/` | Firmware compilé, et les modifications apportées à QMK |
| `app/nouveau/` | Fichiers ajoutés à l'app : alertes, musique, repos, connexions |
| `app/patches/` | Modifications des fichiers existants de l'app |
| `installer.sh` | Récupère le projet d'origine, applique les changements, construit l'app |

## L'app macOS

- **Éditeur** : couleur de chaque touche, effets, préréglages.
- **Alertes** : couleur, motif, zone et vitesse pour Claude Code, ChatGPT/Codex, Antigravity, Mistral Vibe, DeepSeek Harness et les notifications des apps.
- **Musique** : 4 styles, 5 palettes.
- **Repos** : suite d'animations quand le Mac n'est pas utilisé.

Il faut macOS 14.2 ou plus récent, Git et les outils de développement (`xcode-select --install`).

```sh
./installer.sh
```

Ouvre ensuite l'app, puis **Connexions**. Pour les notifications des apps, donne à Ducky RGB l'« Accès complet au disque ». L'app lit quelle app a envoyé une notification, pas son contenu.

Alerte depuis le Terminal, dans `~/duckyxmode-build` :

```sh
./ducky-notify --color ff0000 --pattern sos --repeats 1
```

## Le firmware

Sur un clavier réglé en **suisse français** des deux côtés, AltGr suit les touches Windows, même sur Mac :

| Touches | Résultat |
|---|---|
| AltGr + 2 | @ |
| AltGr + è / ¨ | [ / ] |
| AltGr + à / $ | { / } |
| AltGr + < | \\ |
| AltGr + ^ | ~ |

Le système est détecté au branchement : Échap s'allume 2 secondes, en blanc sur Mac, en bleu sinon. **Fn + T** force le mode Mac et **Fn + G** le mode Windows, jusqu'au débranchement.

**État : flashé sur un DKON1967ST ISO. @ vérifié sur Mac et sur Windows.**

### Flasher

L'outil est [nu-isp-cli](https://github.com/elfmimi/nu-isp-rs) (révision `9c763dd`).

1. Garde un autre clavier à portée de main et débranche le Ducky.
2. Maintiens **D**, rebranche, puis relâche.
3. `nu-isp-cli flash firmware/ducky_sf_suisse_mac_windows.bin`

Le flash efface les macros et l'éclairage enregistrés. Le retour au firmware Ducky passe par son outil officiel V1.12, sous Windows.

SHA-256 : `52caf05debee62cf8f4ed4dd0c3139fc157261b4ebe8586cbc01ebba4124265e`

### Compiler

```sh
git clone https://github.com/qmk/qmk_firmware && cd qmk_firmware
git checkout b1aea2556040c28d58d611c8aef0082b5780bb6d
git submodule update --init --recursive
git apply ../firmware/qmk_ducky_sf_suisse.patch   # adapte le chemin
make ducky/one2sf/1967st/iso:hostrgb
```

## Origine et licences

- L'app et le support RGB du clavier viennent de [Akkamir/ducky-rgb](https://github.com/Akkamir/ducky-rgb). Ce projet n'indique pas de licence pour l'app : son code n'est donc pas recopié ici, `installer.sh` le télécharge chez son auteur.
- Le firmware dérive de [QMK](https://github.com/qmk/qmk_firmware) : GPL-2.0 ou ultérieure, voir `firmware/LICENSE-GPL-2.0`.
- Le décodeur zstd (`app/nouveau/app/Sources/CZstd`) est de Meta, licence BSD.
