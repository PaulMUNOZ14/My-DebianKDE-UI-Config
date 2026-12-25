# Licences des composants tiers

Ce document recense les composants externes intégrés au projet,
leur provenance et les licences déclarées.

## WhiteSur Liquid Dark (thème Plasma)

- Projet de référence : https://github.com/TaqsBlaze/WhiteSur-kde
- Licence déclarée : GPL-3.0
- Auteurs : third-party/WhiteSur-kde-AUTHORS
- Texte de licence : third-party/GPL-3.0.txt
- Documentation : themes/plasma/WhiteSurLiquid-dark/README.md

Le thème local reprend les fichiers du thème WhiteSur-dark
du dépôt de référence, avec des personnalisations documentées.

## WhiteSur-Sharp-dark (Aurorae)

- Projet de référence : https://github.com/vinceliuice/WhiteSur-kde
- Licence déclarée dans les métadonnées locales : GPL-3.0
- Texte de licence : third-party/GPL-3.0.txt
- Documentation : themes/aurorae/WhiteSur-Sharp-dark/README.md

Les sept SVG communs ont été vérifiés identiques à ceux du
projet de référence. decoration.svg et WhiteSur-Sharp-darkrc
sont des versions locales différentes dont l'auteur des
modifications n'est pas identifié.

## WhiteSur Icon Theme

- Projet : https://github.com/vinceliuice/WhiteSur-icon-theme
- Licence : GPL-3.0
- Texte de licence : third-party/GPL-3.0.txt
- Auteurs : third-party/WhiteSur-icon-theme-AUTHORS

Le thème Fluent-Official-Apps n'est pas intégré : sa provenance
et sa licence n'ont pas été établies.

## macOS Dock

- Projet original : https://github.com/Matt-Anis/plasma-macos-dock
- Version de référence : v1.1.1
- Licence déclarée : GPL-2.0+
- Texte de référence : third-party/GPL-2.0.txt

Le plasmoid du dépôt contient des modifications locales.
Celles-ci sont documentées séparément.

## OSD Reposition (script KWin)

- Projet d'origine : https://github.com/MrSnowball-dev/kwin-osd-reposition
- Auteur : Daniil Aleksashin
- Version déclarée : 1.1
- Licence déclarée : GPL-2.0-only
- Texte de licence : kwin/osd-reposition/LICENSE
- Métadonnées : kwin/osd-reposition/metadata.json

Le script local `kwin/osd-reposition/contents/ui/main.qml` est une version
adaptée pour lire sa position via `KWin.readConfig()`, sans XHR ni fichier
d'environnement QML. Les modifications locales sont documentées dans le dépôt.

## Autres composants

Tout composant tiers supplémentaire devra être documenté
avant son intégration ou sa redistribution.

Aucun composant dont la provenance ou les conditions de
redistribution restent incertaines ne doit être ajouté
au projet sans vérification préalable.
