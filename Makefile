# The app (docs/APP.md) is the only part that is built, and what it is built into is
# committed: installing needs no Node.
SHELL = /bin/bash
BUN ?= $(shell command -v bun || echo mise exec bun -- bun)
WEB = app/web
SITE = site
PREFIX ?= /usr
DESTDIR ?=
SHARE = $(DESTDIR)$(PREFIX)/share

.PHONY: dev dev-web app app-test site site-build install

# The app on http://127.0.0.1:5192/, until Ctrl C. The buttons are real.
dev:
	@python3 app/open.py --stop
	exec python3 app/serve.py --stay

# The same with live reload, on http://127.0.0.1:5191/, with the server beside it.
dev-web: $(WEB)/node_modules/.installed
	@python3 app/open.py --stop
	python3 app/serve.py --stay & server=$$!; trap "kill $$server" EXIT; cd $(WEB) && $(BUN) run dev

# Builds app/dist, which is committed.
app: $(WEB)/node_modules/.installed
	cd $(WEB) && $(BUN) run build

app-test: $(WEB)/node_modules/.installed
	bash tests/app/run.sh

# The website (site/README.md) on http://127.0.0.1:5194/, with live reload.
site: $(SITE)/node_modules/.installed
	cd $(SITE) && exec $(BUN) run dev

# Builds site/dist, which is not committed.
site-build: $(SITE)/node_modules/.installed
	cd $(SITE) && $(BUN) run build

$(SITE)/node_modules/.installed: $(SITE)/package.json $(SITE)/bun.lock
	cd $(SITE) && $(BUN) install --frozen-lockfile
	@touch $@

$(WEB)/node_modules/.installed: $(WEB)/package.json $(WEB)/bun.lock
	cd $(WEB) && $(BUN) install --frozen-lockfile
	@touch $@

# For packages (packaging/PKGBUILD): everything that runs, under $(PREFIX)/share/lumenaire.
# Each person then runs "lumenaire install --all" once. In your own home folder a clone
# does without this (README, "Install").
install:
	install -d "$(SHARE)/lumenaire/app" "$(SHARE)/applications" "$(SHARE)/icons/hicolor/scalable/apps" "$(SHARE)/licenses/lumenaire" "$(DESTDIR)$(PREFIX)/bin"
	cp -r --no-preserve=ownership bin lib systemd hooks workarounds examples agents docs LICENSE README.md CHANGELOG.md "$(SHARE)/lumenaire/"
	cp -r --no-preserve=ownership app/dist app/open.py app/serve.py app/ask.py app/lumenaire.desktop "$(SHARE)/lumenaire/app/"
	find "$(SHARE)/lumenaire" -name __pycache__ -type d -prune -exec rm -r {} +
	install -m644 app/lumenaire.desktop "$(SHARE)/applications/lumenaire.desktop"
	install -m644 app/dist/icon.svg "$(SHARE)/icons/hicolor/scalable/apps/lumenaire.svg"
	install -m644 LICENSE "$(SHARE)/licenses/lumenaire/LICENSE"
	ln -sf ../share/lumenaire/bin/lumenaire "$(DESTDIR)$(PREFIX)/bin/lumenaire"
	ln -sf ../share/lumenaire/bin/lumenaire "$(DESTDIR)$(PREFIX)/bin/pc-lights"
