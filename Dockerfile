# syntax=docker/dockerfile:1
# Batocera EmulationStation + freeimage pour SteamBox (sorti de
# SteamBox/Dockerfile.prebuilt le 05/12) : compilés à la demande (make build,
# quand make check signale une nouvelle version), exportés en local (out/)
# puis publiés en release GitHub de ce dépôt (make publish). L'image
# SteamBox télécharge ces archives (root-cachyos/build/prebuilt-fetch).
#
# Chaque étape produit /out/<nom>.tar.zst (arborescence relative à /, extraite
# telle quelle dans l'image) et /out/<nom>.version (une ligne). freeimage est
# un vrai paquet pacman (.pkg.tar.zst), installé par pacman -U pour que ses
# dépendances d'exécution viennent des dépôts.
#
# Même base que l'image SteamBox (cachyos-v3:latest, --pull) : mêmes
# bibliothèques au moment du build. CachyOS est une distribution rolling, donc
# un soname peut changer entre deux make push de SteamBox : ses contrôles ldd
# échouent alors franchement, il faut relancer make build && make publish ici.
ARG CACHYOS_BASE=cachyos/cachyos-v3:latest

# ── Base commune : toolchain + DisableSandboxNetwork (sans lui, pacman refuse
# les hooks dans une étape de build — voir Dockerfile.cachyos).
FROM ${CACHYOS_BASE} AS base
ARG BUILD_DATE
RUN sed -i '/^\[options\]/a DisableSandboxNetwork' /etc/pacman.conf && \
    grep -q '^DisableSandboxNetwork' /etc/pacman.conf || { echo "FATAL: DisableSandboxNetwork non appliqué"; exit 1; }
RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    echo "build ${BUILD_DATE}" && \
    pacman -Syu --needed --noconfirm --noprogressbar base-devel git cmake zstd

# ── freeimage (AUR) — dépendance de build ET d'exécution de Batocera ES,
# retirée des dépôts officiels Arch. makepkg refuse root : utilisateur
# temporaire. Sortie = paquet pacman (installé par pacman -U dans l'image).
FROM base AS freeimage
RUN useradd -m aur-builder && \
    echo 'aur-builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/aur-builder
RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    su aur-builder -c 'cd /tmp && git clone --depth 1 https://aur.archlinux.org/freeimage.git && \
      cd freeimage && makepkg -s --noconfirm --needed' && \
    mkdir -p /out && \
    pkgfile=$(find /tmp/freeimage -maxdepth 1 -name 'freeimage-*.pkg.tar.zst' ! -name '*-debug-*' | head -1) && \
    [ -n "${pkgfile}" ] || { echo "FATAL: paquet freeimage non produit"; exit 1; } && \
    cp "${pkgfile}" /out/freeimage.pkg.tar.zst && \
    echo "freeimage $(basename "${pkgfile}" .pkg.tar.zst)" > /out/freeimage.version

# ── Batocera EmulationStation (24/09) — pas de paquet ni de release binaire,
# compilé depuis les sources (instructions Arch officielles du README).
# ES_REF : branche/tag, vide = branche par défaut. ES_COMMIT (passé par
# make build) : commit attendu, seulement pour la clé de cache de l'étape.
# Correctif HttpApi (05/12) : le commit amont 95ece2a (radio et Plex comme
# sources de musique) déclare getMusicInfo/Sources/Playlists/Queue sous
# #ifdef BATOCERA dans HttpApi.h, mais les définit sans condition à la fin de
# HttpApi.cpp : hors build Batocera, « no declaration matches ». Leurs seuls
# appels (HttpServerThread.cpp) sont sous BATOCERA : les définitions y sont
# mises aussi. Appliqué seulement tant que la ligne repère existe ; à retirer
# quand l'amont l'aura corrigé.
#   -DGL=ON          OpenGL bureau (NVIDIA/Mesa), pas GLES
#   -DCEC=OFF        pas de HDMI-CEC dans un conteneur
#   -DENABLE_PULSE=ON contrôle du volume via PulseAudio/PipeWire au lieu
#                    d'ALSA ("Failed to attach to default card" sinon)
# Traductions (.mo) dans /usr/share/locale : sous Linux ES passe par gettext
# (bindtextdomain sur ./locale/lang relatif au dossier COURANT, sinon
# /usr/share/locale) ; resources/locale n'est lu que par le build Windows.
FROM base AS batocera-es
ARG ES_REF=""
ARG ES_COMMIT=""
COPY --from=freeimage /out/freeimage.pkg.tar.zst /tmp/freeimage.pkg.tar.zst
RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    pacman -U --noconfirm --noprogressbar /tmp/freeimage.pkg.tar.zst && \
    pacman -S --needed --noconfirm --noprogressbar boost rapidjson glu sdl2_mixer \
      libvlc vlc-plugins-base vlc-plugin-ffmpeg libpulse curl freetype2 fribidi alsa-lib systemd-libs && \
    git clone --recursive --depth 1 ${ES_REF:+--branch "${ES_REF}"} \
      https://github.com/batocera-linux/batocera-emulationstation.git /src && \
    cd /src && \
    f=es-app/src/services/HttpApi.cpp && \
    if grep -q '^// The music the control center shows' "${f}"; then \
      sed -i '/^\/\/ The music the control center shows/i #ifdef BATOCERA' "${f}" && \
      echo '#endif' >> "${f}" && \
      echo "correctif HttpApi (fonctions musique sous BATOCERA) appliqué"; \
    fi && \
    ver=$(git log -1 --format='%h (%cs)') && echo "batocera-emulationstation ${ver} (attendu : ${ES_COMMIT:-?})" && \
    cmake -DGL=ON -DCEC=OFF -DENABLE_PULSE=ON -DCMAKE_BUILD_TYPE=Release . && \
    make -j"$(nproc)" && \
    mkdir -p /pkg/opt/batocera-es && \
    strip -o /pkg/opt/batocera-es/emulationstation emulationstation && \
    cp -a resources /pkg/opt/batocera-es/ && \
    for d in locale/lang/*/; do \
      [ -f "${d}LC_MESSAGES/emulationstation2.mo" ] || continue; \
      install -Dm644 "${d}LC_MESSAGES/emulationstation2.mo" \
        "/pkg/usr/share/locale/$(basename "${d}")/LC_MESSAGES/emulationstation2.mo"; \
    done && \
    [ -f /pkg/usr/share/locale/fr/LC_MESSAGES/emulationstation2.mo ] \
      || { echo "FATAL: traduction française d'ES absente"; exit 1; } && \
    mkdir -p /out && tar --zstd -cf /out/batocera-es.tar.zst -C /pkg . && \
    echo "batocera-es ${ver}" > /out/batocera-es.version

# ── Export : tous les /out/* + versions.txt (notes de la release GitHub,
# lu par make check).
FROM base AS collect
COPY --from=freeimage     /out/ /out/
COPY --from=batocera-es   /out/ /out/
RUN cat /out/*.version > /out/versions.txt && cat /out/versions.txt

FROM scratch
COPY --from=collect /out/ /
