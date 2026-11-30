# Harmoniser Dolphin avec les couleurs Noctalia

KColorScheme est un format de palette KDE, utilisé notamment par Dolphin.
Noctalia peut générer cette palette ; il faut ensuite la sélectionner dans un
outil Qt compatible.

Cette procédure est à effectuer sur l’ordinateur CachyOS où MangoWM et Noctalia
sont installés. Ce document prépare les étapes : aucune installation ni
configuration de la machine n’a été effectuée par l’assistant.

## 1. Vérifier les prérequis

La configuration MangoWM du dépôt contient déjà cette variable dans
[`env.conf`](../Dotfiles/mango/cfg/env.conf) :

```ini
env = QT_QPA_PLATFORMTHEME,qt6ct
```

Elle doit également être présente dans la configuration active sur CachyOS.
Si elle vient d’être ajoutée, une nouvelle session peut être nécessaire pour
que toutes les applications héritent de sa valeur.

Le nom du paquet `qt6ct` ne garantit pas à lui seul la prise en charge de
KColorScheme. Ces commandes consultent les paquets installés et les informations
des dépôts configurés, sans installer ni mettre à jour de logiciel :

```bash
pacman -Q qt6ct qt6ct-kde
pacman -Si qt6ct
```

Un message indiquant qu’un de ces paquets est absent ne signifie pas qu’il faut
installer les deux. Examiner les résultats avant de choisir un paquet.
Vérifier les dépôts configurés et le [catalogue CachyOS](https://packages.cachyos.org/)
avant d’envisager l’AUR. Toute installation demande une autorisation distincte.

## 2. Sauvegarder les réglages actuels

Avant l’activation, sauvegarder les configurations existantes de Noctalia et
`~/.config/qt6ct/qt6ct.conf`. Si le fichier de palette
`~/.local/share/color-schemes/noctalia.colors` existe déjà, le sauvegarder aussi.
Conserver ces copies hors des fichiers que Noctalia régénère.

Vérifier si les fichiers actifs sont des liens vers le dépôt : une modification
peut alors toucher les sources versionnées. Les chemins indiqués supposent les
répertoires XDG habituels ; les adapter si la machine utilise d’autres chemins.

## 3. Activer la génération dans Noctalia

1. Ouvrir les paramètres Noctalia avec **Super + Maj + S**.
2. Aller dans **Templates**.
3. Activer **KColorScheme**.

Cette activation génère une palette KDE à partir des couleurs Noctalia. Elle
modifie des fichiers sur la machine cible ; elle ne se limite pas à un aperçu.

## 4. Sélectionner la palette dans Qt6 Configuration Tool

1. Ouvrir **Qt6 Configuration Tool**, ou lancer `qt6ct`.
2. Dans **Appearance / Apparence**, chercher **Color scheme**.
3. Sélectionner **noctalia (KColorScheme)**.
4. Conserver **Breeze** comme style.
5. Cliquer sur **Apply / Appliquer**, puis **OK**.

Si aucune palette portant la mention **(KColorScheme)** n’apparaît, vérifier
la prise en charge KDE de l’outil installé et la génération du modèle Noctalia.
Ne pas remplacer les paquets automatiquement et ne pas renommer une palette Qt
classique en `.colors` : les formats sont différents.

## 5. Vérifier le résultat

Fermer puis rouvrir Dolphin. Vérifier les fonds, les menus, les textes et les
éléments sélectionnés. Changer ensuite la palette Noctalia et vérifier que
Dolphin suit ses couleurs ; le rouvrir si nécessaire.

Après validation, reporter les réglages utiles de `qt6ct.conf` dans le
[`fichier du dépôt`](../Dotfiles/qt6ct/qt6ct.conf). Vérifier le chemin de palette
enregistré : il doit correspondre au compte et aux répertoires de la machine cible.
La palette Qt classique actuellement fournie dans le dépôt n’est pas un
KColorScheme. La configuration Qt5 reste distincte de cette procédure Qt6/Dolphin.

## Retour arrière

1. Désactiver le modèle **KColorScheme** dans Noctalia.
2. Restaurer les réglages Noctalia et `qt6ct.conf` sauvegardés avant l’activation.
3. Restaurer l’ancienne palette si elle a été remplacée.
4. Fermer puis rouvrir Dolphin.

Ne supprimer un fichier nouvellement généré qu’après avoir vérifié qu’il n’est
plus utilisé. Si les configurations actives sont liées au dépôt, examiner le diff
avant toute restauration pour préserver les autres modifications.

## Sources et limites

- [Guide Noctalia : applications Qt et KColorScheme](https://docs.noctalia.dev/noctalia/templates/official/gtk-qt/#qt-applications)
- [Catalogue des paquets CachyOS](https://packages.cachyos.org/)

Les étapes sont fondées sur la documentation consultée. Les paquets installés,
la génération de la palette et le rendu réel sous CachyOS restent à vérifier sur
la machine cible. Les libellés peuvent varier selon la version de Noctalia.
