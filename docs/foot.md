# Foot avec MangoWM et Noctalia

## Configuration préparée

La source est [`foot.ini`](../Dotfiles/foot/.config/foot/foot.ini).
Elle conserve JetBrainsMono Nerd Font à 11 points, ajoute des marges intérieures
de 10 px et un historique de 10 000 lignes. Le curseur de texte est une barre
clignotante et le pointeur de souris se masque pendant la frappe. La cloche
système est désactivée ; les notifications peuvent être activées avec l’exemple
commenté `notify=yes` dans `[bell]`.

Fontconfig choisit automatiquement les variantes gras/italique et les polices
de secours. L’exemple Noto Color Emoji nécessite que cette police soit installée ;
aucune installation n’est effectuée par cette configuration.

## Couleurs Noctalia

Foot inclut `~/.config/foot/themes/noctalia`. Un fichier de secours est fourni
dans le dépôt pour permettre le chargement avant la première génération.
Il ne définit que le fond et le texte ; Noctalia génère ensuite la palette complète.
Le modèle `foot` est déjà sélectionné dans la configuration Noctalia du dépôt.

Après déploiement sur CachyOS, vérifier que le modèle **Foot** est actif dans
**Paramètres Noctalia → Templates** et que le fichier est généré. Adapter le chemin
d’inclusion si `XDG_CONFIG_HOME` diffère de `~/.config`.

Foot ne relit pas sa configuration à la réouverture visuelle du scratchpad.
Pour charger une nouvelle palette, fermer puis relancer le terminal, après avoir
terminé ou sauvegardé les travaux en cours dans sa session.
Si les fichiers sont liés au dépôt, la génération peut modifier le thème versionné.

## Raccourcis conservés

| Raccourci | Action |
| --- | --- |
| Ctrl + Maj + C / V | Copier / coller |
| Ctrl + Maj + R | Rechercher dans l’historique |
| Ctrl + R / S, dans la recherche | Résultat précédent / suivant |
| Échap, dans la recherche | Annuler la recherche |
| Maj + Page précédente / suivante | Parcourir l’historique |
| Ctrl + Maj + Home / End | Début / fin de l’historique conservé |
| Ctrl + Maj + U | Afficher les repères pour copier un lien visible |
| Ctrl + Maj + O | Afficher les repères pour ouvrir un lien visible |
| Ctrl + plus / moins / zéro | Agrandir / réduire / réinitialiser la police |
| Super + F12, dans MangoWM | Ouvrir, afficher ou masquer le scratchpad Foot |

Les raccourcis vers le début et la fin de l’historique sont ajoutés.
Ctrl + Maj + U remplace la saisie Unicode par le mode de copie des liens :
taper les lettres minuscules du repère d’un lien pour le copier, ou Échap pour
annuler. Terminer le repère avec une majuscule peut aussi coller le lien dans le
terminal. Les autres raccourcis par défaut sont conservés.
Le raccourci MangoWM utilise un identifiant dédié `foot-scratchpad` ; la règle
dans `rules.conf` fixe la taille à 60 % de largeur et 40 % de hauteur.
Les fenêtres Foot ordinaires chargent la même police et les mêmes couleurs.

## Application et retour arrière

Cette préparation ne déploie aucun fichier. Avant une application sur CachyOS,
examiner les conflits et sauvegarder la configuration active de Foot et Noctalia,
y compris le thème existant. Le [guide des dotfiles](dotfiles.md) décrit le
déploiement et le retrait des liens Stow.

Pour revenir en arrière, désactiver d’abord le modèle Foot dans Noctalia si
nécessaire, puis restaurer les fichiers sauvegardés et relancer Foot.
Examiner les liens et les modifications du dépôt avant toute restauration.

## Vérifications et limites

La structure INI, l’inclusion du thème fourni et le format des couleurs ont été
contrôlés statiquement. Foot n’est pas disponible sur la machine de préparation :
son analyseur, les polices, le rendu, les raccourcis et le scratchpad restent à
valider sur CachyOS. Aucune installation ni exécution de Foot n’a eu lieu.

- [Manuel Foot : paramètres et raccourcis](https://man.archlinux.org/man/foot.ini.5.en)
- [Modèles Noctalia](https://docs.noctalia.dev/noctalia/theming/app-theming/)
