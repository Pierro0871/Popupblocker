# Bloqueur de popups, d'Internet et du démarrage (Windows)

Petit programme avec interface pour reprendre la main sur tes applications :

- **fermer automatiquement les popups** d'applications choisies (reconnues par leur titre ou leur type de fenêtre) ;
- **couper l'accès Internet** d'une application d'une simple case à cocher, ou **à tout Adobe** d'un coup (Pare-feu Windows) ;
- **interdire le lancement** d'une application ;
- **gérer le démarrage de Windows** : applications, services et tâches planifiées ;
- **mettre tout en pause** pendant 15 minutes ou 1 heure ;
- historique, export et import des réglages, thème sombre, lancement avec Windows ;
- **mise à jour** intégrée depuis ce dépôt.

📖 **[Lire le tutoriel complet](TUTORIEL.md)**

## Installation rapide

1. Télécharge le dépôt (bouton vert **Code > Download ZIP**) et décompresse-le.
2. Double-clique sur **`Lancer Bloqueur.bat`** et accepte la demande administrateur.

Les réglages sont enregistrés dans `config.json`, à côté du programme. Ce fichier n'est jamais remplacé par une mise à jour.

## Publier une nouvelle version

1. Modifier `BloqueurApp.ps1` et augmenter `$Version` en haut du fichier.
2. Mettre le même numéro dans `version.txt`.
3. Pousser sur la branche `main` : le bouton « Mise à jour » du programme proposera la nouvelle version.
