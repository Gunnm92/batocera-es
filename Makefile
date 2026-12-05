# Pipeline de release batocera-es (voir README.md) : Batocera EmulationStation
# + freeimage compilés pour SteamBox, publiés en release GitHub.
#
# DOCKER : la session porte des variables TLS qui cassent le proxy de socket
# (docker-socket-proxy:2375 sans TLS) : elles sont retirées ici.
DOCKER ?= env -u DOCKER_TLS_VERIFY -u DOCKER_CERT_PATH DOCKER_HOST=tcp://docker-socket-proxy:2375 docker
REPO ?= Gunnm92/batocera-es

# ES_REF : branche ou tag d'ES (vide = branche par défaut). ES_COMMIT, résolu
# AVANT le build et passé en argument, change la clé de cache de l'étape
# d'ES dès que l'amont bouge : sans lui, le git clone en cache garderait un
# ancien ES.
ES_REF ?=
ES_COMMIT ?= $(shell git ls-remote https://github.com/batocera-linux/batocera-emulationstation.git $(if $(ES_REF),$(ES_REF),HEAD) | head -n1 | cut -f1)
BUILD_ARGS := --build-arg BUILD_DATE="$(shell date -u +%Y-%m-%dT%H:%M:%SZ)" \
  $(if $(ES_REF),--build-arg ES_REF=$(ES_REF)) \
  $(if $(ES_COMMIT),--build-arg ES_COMMIT=$(ES_COMMIT))

.PHONY: build publish check lint clean

# Produit out/batocera-es.tar.zst, out/freeimage.pkg.tar.zst, leurs .version
# et out/versions.txt. Dossier vidé avant : l'export n'efface pas les
# fichiers d'un ancien build.
build:
	rm -rf out
	$(DOCKER) buildx build --builder default --pull --platform linux/amd64 \
	  --provenance=false --sbom=false --progress plain \
	  $(BUILD_ARGS) $(ARGS) \
	  --output type=local,dest=out .
	@cat out/versions.txt

# Publie out/ en release GitHub batocera-es-AAAAMMJJ-HHMM (triable : c'est la
# plus récente que prend le make push de SteamBox).
publish:
	@test -s out/versions.txt || { echo "FATAL: out/versions.txt absent, lancer make build"; exit 1; }
	@rel="batocera-es-$$(date -u +%Y%m%d-%H%M)"; \
	echo "release $${rel} sur $(REPO)"; \
	gh release create "$${rel}" --repo $(REPO) --latest \
	  --title "$${rel}" --notes-file out/versions.txt \
	  out/*.tar.zst out/*.version out/versions.txt

# Compare la dernière release à l'amont (HEAD d'ES, AUR freeimage).
check:
	@./check.sh $(REPO)

lint:
	$(DOCKER) run --rm -i koalaman/shellcheck-alpine:stable shellcheck -s bash -S warning - < check.sh
	$(DOCKER) run --rm -i hadolint/hadolint hadolint --no-color --failure-threshold warning \
	  --ignore DL3059 --ignore DL4006 --ignore DL3003 - < Dockerfile

clean:
	rm -rf out
