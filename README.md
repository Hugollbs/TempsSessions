# Temps Sessions

> **In English:** macOS menu bar app to track time per activity with global keyboard shortcuts, with a statistics dashboard. Written in Swift, data stays local by default.
> This is a personal tool: the category names are mine (editable in `Sources/TempsSessionsCore/SessionCategory.swift`), and the link with my planning app, *Project*, is optional: the app works without it.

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
| `⌃⌥T` | Choisir une étape de Project (panneau en haut à droite) |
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

## Étapes de Project (`⌃⌥T`)

`⌃⌥T` ouvre un panneau en haut à droite avec le **prochain pas de chaque projet** de Project, du plus exigeant
(heures par jour) au moins exigeant. `↑` `↓` choisissent, `⏎` lance, `Esc` (ou `⌃⌥T` de nouveau) ferme.
Choisir une étape ferme la session en cours et en lance une dans la catégorie **Project**, avec l'étape enregistrée.

- Le panneau prend le clavier **sans activer l'app** : l'app où tu travailles reste au premier plan.
- Une ligne montre le temps déjà passé sur l'étape (« déjà 1 h 20 ») et si elle est « à reprendre » ; une étape
  laissée à reprendre est présélectionnée à l'ouverture suivante.
- **Fin de session.** Quand tu arrêtes (`⌃⌥S`) ou changes d'activité depuis une étape, un mini-choix demande
  **Terminé** ou **À reprendre** (présélectionné). `Esc` ignore la question : l'étape reste à faire. Pas de question
  quand la session se ferme toute seule (veille, écran verrouillé).
- **Terminé** coche l'étape dans Project tout de suite : l'app envoie une proposition « étape terminée » (avec le temps
  mesuré) que Project applique aussitôt. Le jeton ne peut appliquer que ça (une proposition faite seulement d'étapes
  terminées) et rien d'autre du plan. Il n'y a pas d'annulation : une étape cochée par erreur se décoche dans Project comme
  les autres. Si le serveur est injoignable, l'envoi est retenté au
  prochain lancement ou à la prochaine ouverture du panneau.
- Le menu liste les dernières étapes travaillées avec le temps réel passé (✓ terminé, ↻ à reprendre).

Connexion : l'app lit `~/.config/project/server` et `~/.config/project/token` (les mêmes que le skill `/project`) à chaque
appel, sans les recopier. Pour vérifier : `TempsSessions --check-project` (lecture seule). Si Tailscale est coupé,
le panneau affiche la dernière liste connue (« hors ligne »), ou « Project injoignable » s'il n'en a pas.

### Tes heures dans Project

Chaque session faite **sur une étape** (lancée par `⌃⌥T`) est envoyée à Project avec l'identifiant du projet et de
l'étape : c'est la source des heures réelles que `/project` lit pour recalibrer les estimations. Il n'y a plus de nom à
faire correspondre à la main.

- **Une session par étape.** Le temps N7, AE, Échecs ou Divertissement lancé au raccourci classique reste chez toi,
  dans tes statistiques : il n'appartient à aucun projet, donc il n'est pas envoyé.
- **Ça marche sans Project.** Sans `~/.config/project`, hors ligne ou si plante est éteint, l'app fonctionne comme avant.
  Les heures restent dans `sessions.json` et partent dès que c'est possible (au lancement, à chaque changement de session,
  puis chaque minute). Un `⚠︎` dans le menu dit « Heures non envoyées à Project » tant que ça échoue.
- **Jamais deux fois.** La session est envoyée avec son identifiant : la renvoyer remplace la précédente. Une session en
  cours est envoyée chaque minute jusqu'à son dernier signe de vie.
- **Tes anciennes sessions avec une étape** (créées depuis `⌃⌥T`) partent au premier lancement ; les autres, sans étape,
  restent en local.
- Si le projet a disparu de Project (404) ou refuse les données (400, 422), la session est ignorée, sans réessayer.

## Statistiques

Menu de la barre → **Statistiques…** ouvre un tableau de bord (clair ou sombre selon ton Mac).

- **Périodes :** jour, semaine, mois (navigables avec ‹ › ou les flèches ← →), 7 jours, 30 jours, tout, ou dates personnalisées.
- **Chiffres clés :** temps total, nombre de sessions, durée moyenne, plus longue session, avec l'évolution par rapport à la période précédente.
- **Répartition** par catégorie (part, durée, moment de la journée habituel), **évolution** en barres empilées (survole une barre pour le détail), **rythme de la semaine** (jour × heure), et **À retenir** (meilleur jour, pic d'activité, série de jours consécutifs, jours actifs, moyenne).

Les heures affichées sont dans le fuseau de ton Mac.

## Limites connues

- Les sessions « Project » forment une catégorie à part : leur temps ne s'ajoute pas à N7 ou AE. Une version de l'app
  antérieure à 1.2.0 ne sait pas lire un fichier qui les contient (copie de sécurité dans `sauvegardes/`).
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

Tout reste **en local**, sauf si la connexion à Project est configurée (voir [Étapes de Project](#étapes-de-project-t)) : les heures des sessions faites sur une étape lui sont alors envoyées. Les sessions sont dans un fichier JSON lisible :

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
