# The app (docs/APP.md). The engine and the panel need no building.
SHELL = /bin/bash
BUN ?= $(shell command -v bun || echo mise exec bun -- bun)
WEB = app/web

.PHONY: dev dev-web app app-test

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

$(WEB)/node_modules/.installed: $(WEB)/package.json $(WEB)/bun.lock
	cd $(WEB) && $(BUN) install --frozen-lockfile
	@touch $@
