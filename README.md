# Temps Sessions

> **In English:** macOS menu bar app to track time per activity with global keyboard shortcuts, with a statistics dashboard. Written in Swift, data stays local.

App macOS (barre de menus) pour mesurer son temps **par activité, au clavier**.

Pas de minuteur à régler à l'avance : un raccourci global lance une catégorie, et lancer
une autre catégorie ferme automatiquement la précédente. Un petit widget en haut à droite
confirme le changement, sans notification et sans voler le focus.

![Les états du widget](docs/apercu-widget.png)

*(Rendu des états du widget sur un fond neutre, généré par `TempsSessions --render-preview`.)*

## Raccourcis

Tous les raccourcis sont globaux : ils marchent quelle que soit l'app au premier plan.

| Raccourci | Action |
|---|---|
| `⌃⌥D` | Divertissement |
| `⌃⌥E` | Échecs |
| `⌃⌥N` | N7 |
| `⌃⌥A` | AE |
| `⌃⌥S` | Arrêter la session en cours |

Les lettres suivent **la disposition de ton clavier** (AZERTY, QWERTY…), y compris si tu en changes.
`⌘ + lettre` n'est pas utilisé : il volerait `⌘C`, `⌘V`, `⌘A`… à toutes les autres apps.

## Comportement

- **Une seule session à la fois.** Démarrer une catégorie ferme la précédente à cet instant.
- Relancer la catégorie déjà en cours ne fait rien (le widget indique « Déjà en cours »).
- La session se **ferme** quand le Mac passe en veille, quand l'écran s'éteint ou se verrouille,
  et quand tu quittes l'app. Elle ne reprend pas toute seule : tu relances ta catégorie.
- Si l'app plante ou si le Mac s'éteint, la session est terminée au dernier « signe de vie »
  (enregistré chaque minute), pas au moment du relancement.
- Une seule instance par dossier de données : une seconde copie refuse de démarrer
  (sinon les deux se réécriraient `sessions.json` et des sessions seraient perdues).
- Si l'écriture sur le disque échoue, un avertissement `⚠︎` apparaît dans le menu.
- L'icône de la barre de menus montre la catégorie et la durée. Son menu donne les totaux du jour
  et de la semaine, et permet de lancer ou d'arrêter une catégorie à la souris.

## Statistiques

Menu de la barre → **Statistiques…** ouvre un tableau de bord (clair ou sombre selon ton Mac).

- **Périodes :** jour, semaine, mois (navigables avec ‹ › ou les flèches ← →), 7 jours, 30 jours, tout, ou dates personnalisées.
- **Chiffres clés :** temps total, nombre de sessions, durée moyenne, plus longue session, avec l'évolution par rapport à la période précédente.
- **Répartition** par catégorie (part, durée, moment de la journée habituel), **évolution** en barres empilées (survole une barre pour le détail), **rythme de la semaine** (jour × heure), et **À retenir** (meilleur jour, pic d'activité, série de jours consécutifs, jours actifs, moyenne).

Les heures affichées sont dans le fuseau de ton Mac.

## Limites connues

- `⌃⌥` est aussi le modificateur de VoiceOver : les raccourcis peuvent entrer en conflit s'il est actif.
- Un changement d'utilisateur rapide (sans verrouiller l'écran) ne ferme pas la session.
- Les dates sont enregistrées à la seconde près.
- Les durées sont mesurées avec l'horloge interne du Mac (qui ignore les changements d'heure) : régler
  l'heure à la main pendant une session ne fausse pas sa durée. Si l'heure recule, la session suivante
  peut chevaucher la précédente, au plus de la durée du recul.
- Le fichier JSON est réécrit en entier à chaque changement et chaque minute : sans souci pour des
  mois d'usage, mais il grossit sans limite.

## Installer

Prérequis : macOS 13 ou plus, et Xcode (ou ses outils en ligne de commande) pour compiler.

```bash
git clone https://github.com/Hugollbs/temps-sessions.git
cd temps-sessions
./scripts/build-app.sh
```

Le script écrit `build/TempsSessions.app` (signature « ad hoc », sans compte développeur).
Pour l'utiliser, copie-la où tu veux, par exemple dans `/Applications`, puis ouvre-la.
Aucune permission système (Accessibilité, enregistrement d'écran…) n'est demandée.

## Données

Tout reste **en local**, rien n'est envoyé sur le réseau. Les sessions sont dans un fichier JSON lisible :

```
~/Library/Application Support/TempsSessions/sessions.json
```

Les heures y sont en **UTC** (le `Z` final) : en hiver en France, `09:52:12Z` veut dire 10:52. C'est voulu, l'app convertit à l'affichage.

Au premier lancement de chaque nouvelle version, une copie de l'historique est faite dans
`sauvegardes/sessions-v<version>.json` (même dossier) avant toute écriture : une mise à jour ne perd donc pas tes sessions.

Si ce fichier devient illisible, il n'est jamais écrasé : il est renommé `sessions.illisible-<date>.json`
et l'app repart d'un historique vide.

## Développer

```bash
swift build        # compiler
swift test         # lancer les tests
swift run TempsSessions   # lancer l'app depuis le terminal
```

Pour ne pas toucher à tes vraies données pendant les essais :

```bash
TEMPS_DATA_DIR=/tmp/essai TEMPS_DEBUG=1 swift run TempsSessions
```

Structure :

- `Sources/TempsSessionsCore` : logique pure (sessions, stockage, statistiques), testée.
- `Sources/TempsSessions` : l'app (raccourcis globaux, widget, barre de menus).
- `Tests/TempsSessionsCoreTests` : tests unitaires.
- `scripts/build-app.sh` : assemble le `.app`.

Les catégories (noms, couleurs, lettres) sont définies à un seul endroit :
`Sources/TempsSessionsCore/SessionCategory.swift`.

## Crédits

Le style du widget (capsule noire, texte blanc, une couleur d'accent) s'inspire de la Dynamic Island de
[Vorssaint](https://github.com/vorssaint/vorssaint-utils). Aucun code n'en est repris.
