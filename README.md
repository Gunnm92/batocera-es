# batocera-es

[Batocera EmulationStation](https://github.com/batocera-linux/batocera-emulationstation)
et sa dépendance [freeimage](https://aur.archlinux.org/packages/freeimage) (AUR),
compilés sur CachyOS pour l'image [SteamBox](https://github.com/Gunnm92/SteamBox).
ES n'a ni paquet ni release binaire : il est compilé depuis les sources, puis
publié ici en release GitHub. SteamBox télécharge la dernière release à chaque
`make push`, au lieu de recompiler.

Ces composants étaient construits par `Dockerfile.prebuilt` dans SteamBox
jusqu'au 05/12/2026.

## Releases

Tag `batocera-es-AAAAMMJJ-HHMM`. Fichiers :

| Fichier | Contenu |
|---|---|
| `batocera-es.tar.zst` | `/opt/batocera-es` (binaire + resources) et traductions dans `/usr/share/locale`, extrait à la racine |
| `freeimage.pkg.tar.zst` | paquet pacman, installé par `pacman -U` |
| `*.version`, `versions.txt` | versions embarquées (notes de la release) |

## Utilisation

```bash
make check      # compare la dernière release à l'amont (HEAD d'ES, AUR freeimage)
make build      # compile dans out/ (aucun registre)
make publish    # publie out/ en release GitHub (gh authentifié)
make lint       # shellcheck + hadolint
```

Puis `make push` dans SteamBox, qui prend la nouvelle release
(`make push ES_TAG=batocera-es-…` pour revenir à une précédente).

À relancer quand `make check` signale une nouvelle version, ou quand le build
de SteamBox échoue sur « bibliothèque manquante pour emulationstation ».
CachyOS est une distribution rolling : une bibliothèque peut changer de soname,
et ES doit alors être recompilé sur la base à jour.

Variables : `ES_REF` (branche ou tag d'ES, défaut : branche par défaut),
`REPO` (dépôt des releases, défaut `Gunnm92/batocera-es`), `ARGS`
(arguments supplémentaires de `docker buildx build`).

## Options de compilation d'ES

- `-DGL=ON` : OpenGL bureau (NVIDIA/Mesa), pas GLES ;
- `-DCEC=OFF` : pas de HDMI-CEC dans un conteneur ;
- `-DENABLE_PULSE=ON` : volume par PulseAudio/PipeWire au lieu d'ALSA.

Les traductions (`.mo`) vont dans `/usr/share/locale` : sous Linux, ES ne lit
pas `resources/locale` (réservé au build Windows).
