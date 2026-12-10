# AGENTS.md

Repères pour les agents qui travaillent sur ce dépôt.

## Documentation

- `README.md` : présentation, fonctionnalités, stack et liens vers le reste de la documentation.
- `doc/architecture.md` : composants et flux ; `doc/api.md` : API REST v1 et hub WebSocket.
- `doc/installation.md` : installation Docker Compose et configuration ; `doc/nas-ugreen.md` : installation de référence sur le NAS et déploiement.
- `app/README.md` : client Flutter.
- Design : les maquettes ne sont plus dans le dépôt. Elles sont sur le canvas Design « tty.fm — app de streaming musical » (https://claude.ai/artifact/9qH68YKt5fc4avxy16o9KK), lisible avec les outils d'artefacts Claude, et font foi pour les détails visuels.
- `doc/conventions.md` : guide rapide, branches, commits, pull requests, reverts et vérifications.
- `doc/roadmap.md` : historique du projet, issues ouvertes et écarts entre les maquettes et l'app. À lire avant de choisir une tâche, et à mettre à jour quand une issue est fermée ou qu'un écart est corrigé.

## Façon de travailler

- Une branche par changement, partie de `origin/main` et nommée selon `doc/conventions.md` avec pour préfixe le type du changement, comme pour les commits (`feat/`, `fix/`, `refactor/`, `chore/`, `docs/`, `ci/`, `revert/`…) ; commits en anglais au format Conventional Commits, **portée obligatoire** (`server`, `app`, `recommender`, `doc` ou `repo` : `fix(app): …`) ; fusion par merge commit classique, jamais en squash : les commits de la branche arrivent tels quels sur `main`.
- Annuler un changement : `revert(#<n° de la PR>): <en-tête du commit annulé>` avec un pied `Refs: <sha>`, jamais le message de `git revert` ni le bouton « Revert » de GitHub tels quels (`doc/conventions.md`, § 5).
- Avant de committer dans un nouveau clone, lancer `tools/setup-git.sh` : il active le modèle de message et les hooks qui vérifient les messages de commit et le nom de la branche. `tools/conventions/check.sh` permet de vérifier à la main (`check.sh title "<titre de la PR>"`, `check.sh commits origin/main HEAD`).
- La CI vérifie chaque PR : `.github/workflows/ci.yml` le format, le lint, les tests et le build du serveur, de l'app et du recommender, ainsi que la construction des images Docker (job `docker`) ; `.github/workflows/conventions.yml` le nom de la branche, le titre de la PR et chaque commit. GitHub ne bloque pas la fusion quand un job échoue (pas de protection de branche sur ce plan) : ne pas fusionner tant que les deux ne sont pas verts.
