# Bloqueur de popups et d'Internet (Windows)

Petit programme avec interface pour :

- **fermer automatiquement les popups** d'applications choisies (reconnues par leur titre ou leur type de fenêtre) ;
- **couper l'accès Internet** d'une application, d'une simple case à cocher (règles du Pare-feu Windows) ;
- **gérer les applications lancées au démarrage de Windows** (bouton « Démarrage de Windows… ») ;
- **se mettre à jour** depuis ce dépôt (bouton « Mise à jour »).

## Installation

1. Télécharge le dépôt (bouton vert **Code > Download ZIP**) et décompresse-le.
2. Double-clique sur **`Lancer Bloqueur.bat`** et accepte la demande administrateur (nécessaire pour le Pare-feu).

Les réglages sont enregistrés dans `config.json`, à côté du programme (ce fichier n'est jamais remplacé par une mise à jour).

## Utilisation

- **Bloquer une popup ouverte** : affiche les fenêtres ouvertes ; choisis la popup (pas la fenêtre principale de l'appli).
- **Case à cocher** devant une application : coupe / rend son accès Internet.
- **Modifier** (ou double-clic) : nom du processus, programme `.exe`, Internet, liste des popups.
- Fermer la fenêtre laisse le programme actif près de l'horloge (clic droit > Quitter pour l'arrêter).

## Publier une nouvelle version

1. Modifier `BloqueurApp.ps1` et augmenter `$Version` en haut du fichier.
2. Mettre le même numéro dans `version.txt`.
3. Pousser sur la branche `main` : le bouton « Mise à jour » du programme la proposera.
