# Coulisse

Coulisse range les icônes de la barre des menus de macOS : ce qui ne sert pas passe en coulisse, et revient d'un clic.

> **Basé sur [Hidden Bar](https://github.com/consolelabs/hidden)** de Dwarves Foundation et Console Labs, sous licence MIT.
> Coulisse est un fork indépendant : il n'est ni affilié à Console Labs ni soutenu par eux.
> Le README original de Hidden Bar est conservé dans [`docs/README-HiddenBar.md`](docs/README-HiddenBar.md).

## Ce que Coulisse ajoute à Hidden Bar

- **Fenêtre des icônes** : quand la barre est pleine (encoche, petit écran), un clic sur la flèche ouvre les icônes masquées dans une petite fenêtre, y compris celles que macOS 27 range sous son bouton «. Tapez pour filtrer, ⌘1–⌘9 pour ouvrir.
- **Profils** : plusieurs dispositions d'icônes, qui changent seules selon l'écran branché ou l'alimentation (batterie, secteur).
- **Règles par app** : afficher une icône masquée seulement quand une app précise est au premier plan, ou le temps que son icône change (nouvelle notification, état qui bascule).
- **Suggestions** : Coulisse repère les icônes masquées que vous ouvrez souvent et propose de les laisser visibles.
- **Masquage automatique plus fin** : délais de 2 s à 5 min, décompte à partir du moment où la souris quitte la barre, repli quand on change d'app.
- **Écrans** : tout afficher quand un écran externe est branché, ou quand le Mac est fermé sur un écran externe.
- **Apparence de la barre** : espacement des icônes (réglage de macOS) et teinte de la barre, qui suit aussi le plein écran.
- **Recherche** : la palette trouve aussi les icônes visibles ; ⌘1–⌘9 ouvrent un résultat.
- **Fichier de réglages** : exporter et importer réglages, profils et règles.

## Installation

**[⬇︎ Télécharger Coulisse 1.1.0 (DMG)](https://github.com/Nodoosito/coulisse/releases/latest/download/Coulisse-1.1.0.dmg)**, ou sur [Gumroad](https://lucasnodoo.gumroad.com/l/coulisse) (gratuit, prix libre).

1. Ouvrez le DMG et glissez **Coulisse** dans **Applications**. Coulisse ne masque les icônes que depuis ce dossier.
2. Lancez Coulisse. L'app est signée et notarisée par Apple : macOS l'ouvre sans avertissement.
3. Accordez l'accès **Accessibilité** quand Coulisse le demande (obligatoire sur macOS 27).
4. Quittez Hidden Bar s'il tourne encore : deux gestionnaires de barre des menus en même temps se gênent.

Une question ? [Assistance](https://nodoo.studio/coulisse/assistance/) · [Confidentialité](https://nodoo.studio/coulisse/confidentialite/) · [Conditions d'utilisation](https://nodoo.studio/coulisse/conditions/) · contact@nodoo.studio

## Compiler soi-même

Xcode 27 ou plus récent, macOS 13 minimum.

```sh
xcodebuild -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -configuration Release-Direct build
```

Pour signer avec votre propre compte, remplacez `DEVELOPMENT_TEAM` dans le projet par votre identifiant d'équipe Apple.

## Licence

MIT. Voir [`LICENSE`](LICENSE) : les copyrights de Dwarves Foundation et de Console Labs y sont conservés.
