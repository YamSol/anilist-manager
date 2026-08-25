# Porta de entrada dos comandos do repositório.
#
#   make            # lista os alvos
#   make verify     # o mesmo que o CI roda
#
# Este arquivo delega: quem define o que cada comando faz continua sendo o
# `package.json`. Duplicar a lógica aqui criaria uma segunda fonte de verdade que
# sairia de sincronia com o CI — que chama `npm run verify` diretamente.
#
# No Windows, requer um make com shell POSIX (msys2, git-bash ou WSL).
#
# Se o `npm` do PATH for um shim de gerenciador de versão (mise, asdf, volta), ele pode
# falhar quando o make o invoca pelo shell filho — no mise, `cannot find binary path`. O
# shim resolve a versão a partir do processo que o chamou, e essa resolução não sobrevive
# a msys2 e git-bash misturados no mesmo PATH. Aponte para o binário real, no shell:
#
#   make NPM="$(mise which npm)" install

SHELL := /bin/sh
.DEFAULT_GOAL := help

NPM ?= npm
COMPOSE ?= docker compose -f deploy/docker-compose.yml
IMAGE ?= anilist-manager
PORT ?= 3000

# `npm ci` reescreve este arquivo; usá-lo como sentinela reinstala as dependências
# quando um manifest muda e as ignora quando não muda.
STAMP := node_modules/.package-lock.json
MANIFESTS := package.json package-lock.json packages/core/package.json apps/web/package.json

##@ Ajuda

# Um alvo se documenta com `## texto` na própria linha; uma seção, com `##@ texto`.
.PHONY: help
help: ## Lista os alvos disponíveis
	@awk 'BEGIN { FS = ":.*##" } \
		/^##@ / { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } \
		/^[a-zA-Z0-9_-]+:.*##[^@]/ { printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@echo ""

##@ Dependências

$(STAMP): $(MANIFESTS)
	$(NPM) ci --no-audit --no-fund
	@touch $@

.PHONY: install
install: $(STAMP) ## Instala as dependências (npm ci) se os manifests mudaram

.PHONY: reinstall
reinstall: ## Apaga node_modules e instala do zero
	rm -rf node_modules packages/core/node_modules apps/web/node_modules
	$(MAKE) install

.PHONY: browsers
browsers: install ## Baixa o chromium do playwright (necessário uma vez, antes do e2e)
	npx playwright install --with-deps chromium

##@ Desenvolvimento

.PHONY: dev
dev: install ## Servidor de desenvolvimento com HMR (porta 5173)
	$(NPM) run dev

.PHONY: build
build: install ## Compila o core e gera apps/web/dist/, servido na raiz
	$(NPM) run build

.PHONY: build-pages
build-pages: install ## Idem, com o prefixo de subcaminho do GitHub Pages
	$(NPM) run build:pages

.PHONY: preview
preview: build ## Serve o dist/ já buildado (porta 3000)
	$(NPM) run preview

##@ Qualidade

.PHONY: verify
verify: install ## lint + typecheck + coverage + build — o que o CI roda
	$(NPM) run verify

.PHONY: lint
lint: install ## ESLint em todo o repositório
	$(NPM) run lint

.PHONY: lint-fix
lint-fix: install ## ESLint com --fix
	$(NPM) run lint:fix

.PHONY: format
format: install ## Prettier em todo o repositório
	$(NPM) run format

.PHONY: format-check
format-check: install ## Prettier em modo verificação, sem escrever
	$(NPM) run format:check

.PHONY: typecheck
typecheck: install ## tsc --noEmit no core e svelte-check na web
	$(NPM) run typecheck

.PHONY: test
test: install ## Testes unitários (vitest)
	$(NPM) run test

.PHONY: test-watch
test-watch: install ## Testes unitários em modo watch
	$(NPM) run test:watch

.PHONY: coverage
coverage: install ## Testes com cobertura e o gate de 90% do core (RNF-08)
	$(NPM) run test:coverage

.PHONY: e2e
e2e: install ## Testes de ponta a ponta (playwright) — veja `make browsers`
	$(NPM) run test:e2e

##@ Container

.PHONY: docker-build
docker-build: ## Builda a imagem a partir da raiz do repositório
	docker build -f deploy/Dockerfile -t $(IMAGE) .

.PHONY: docker-run
docker-run: ## Roda a imagem buildada na porta 3000 do host
	docker run --rm -p $(PORT):8080 $(IMAGE)

.PHONY: up
up: ## Sobe o compose na porta 3000, rebuildando a imagem
	$(COMPOSE) up --build -d

.PHONY: down
down: ## Derruba o compose
	$(COMPOSE) down

.PHONY: logs
logs: ## Acompanha os logs do container
	$(COMPOSE) logs -f

##@ Limpeza

.PHONY: clean
clean: ## Remove artefatos de build, cobertura e relatórios de teste
	rm -rf packages/core/dist apps/web/dist coverage playwright-report test-results

.PHONY: distclean
distclean: clean ## Idem, mais node_modules e o cache do vite
	rm -rf node_modules packages/core/node_modules apps/web/node_modules .vite
