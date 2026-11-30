# Pilote vidéo radeon sur iMac 2006 (EFI 32 bits) — antiX Linux

[English version](README.en.md)

Sur un iMac de 2006, Linux ne démarre souvent qu'avec `nomodeset` : pas d'accélération
vidéo. Sans cette option, l'écran reste noir et le noyau indique :

```
radeon 0000:01:00.0: Invalid PCI ROM header signature
[drm:radeon_get_bios [radeon]] *ERROR* Unable to locate a BIOS ROM
radeon 0000:01:00.0: Fatal error during GPU init
```

En démarrage EFI, le BIOS de la carte graphique n'est pas disponible en mémoire.
`imac-video.sh` copie le BIOS de **votre** carte lors d'un démarrage en mode BIOS,
puis ajoute une entrée GRUB qui le recharge à chaque démarrage.

## Ce qui a été testé

| Élément | Configuration |
|---|---|
| Machine | iMac5,1 (Core 2 Duo, EFI 32 bits) |
| Carte graphique | ATI Mobility Radeon X1600 (`1002:71c5`) |
| Chipset | Intel 945 (`8086:27a0`) |
| Système | antiX 26.1 64 bits, noyau `5.10.256-antix.1-amd64-smp`, GRUB 2.12 |
| Résultat | 1680x1050, accélération active, OpenGL 2.1 (pilote r300) |

**Une seule machine a été testée.** Le script refuse les autres chipsets, car les
registres utilisés sont propres à l'Intel 945. `--force` passe outre, à vos risques.

## Avant de commencer

- Sauvegardez vos données. Le script modifie la configuration de démarrage.
- Gardez une entrée avec `nomodeset` dans le menu GRUB : c'est votre secours.
- Il faut un CD-R ou DVD-R vierge. Sur ces Mac, le démarrage en mode BIOS passe par
  le lecteur de disques.
- Paquets (Debian / antiX) :

```
sudo apt install grub-common grub-pc-bin grub-efi-ia32-bin xorriso mtools growisofs
```

N'installez pas `grub-pc` à la place de votre GRUB EFI : seuls les fichiers
`grub-pc-bin` sont nécessaires.

## Utilisation

```
git clone https://github.com/sandwitcherz/antiX_video_imac.git
cd antiX_video_imac
sudo ./imac-video.sh check
```

### 1. Fabriquer et graver le disque

```
sudo ./imac-video.sh make-cd --burn /dev/sr0
```

Le disque contient votre noyau actuel et démarre votre système installé.

### 2. Démarrer en mode BIOS

Redémarrez avec le disque et maintenez la touche **Option (Alt)** dès le son de
démarrage. Choisissez le disque, souvent nommé « Windows ». Le chargement est lent.

### 3. Copier le BIOS vidéo

```
sudo ./imac-video.sh dump
```

La copie est vérifiée (signature, somme de contrôle) et placée dans `/root/vbios.bin`.

### 4. Essayer

Redémarrez normalement, sans le disque, puis :

```
sudo ./imac-video.sh install
```

Redémarrez et **choisissez la nouvelle entrée** dans le menu GRUB.

### 5. La garder par défaut

Si l'affichage fonctionne :

```
sudo ./imac-video.sh install --default
```

## Options

| Option | Effet |
|---|---|
| `--kernel VERSION` | noyau à utiliser (par défaut : celui en cours) |
| `--title "NOM"` | nom de l'entrée dans le menu |
| `--output FICHIER` | image créée par `make-cd` |
| `--dry-run` | avec `install` : affiche l'entrée sans rien écrire |
| `--force` | continue sur un matériel non testé |

L'entrée vise un noyau précis. Après un changement de noyau, relancez `install`
avec `--kernel`.

## En cas de problème

- **Écran noir sur la nouvelle entrée** : redémarrez et choisissez une entrée avec
  `nomodeset`. Avec SSH activé, `dmesg | grep radeon` donne souvent la cause.
- **Revenir en arrière** : `sudo ./imac-video.sh uninstall`. Chaque installation
  crée aussi une sauvegarde dans `/root/imac-video-sauvegarde-*`.
- **Blocage au démarrage même avec `nomodeset`** : sur la machine testée, le noyau
  `6.6` se bloquait au démarrage automatique. Le noyau `5.10` fourni par antiX démarre
  correctement : `sudo ./imac-video.sh install --kernel 5.10.256-antix.1-amd64-smp`.

## Comment ça marche

L'entrée GRUB, avant de lancer le noyau :

1. rend la zone mémoire `C0000-CFFFF` inscriptible (registres PAM du chipset) ;
2. y copie le BIOS vidéo avec `loadbios`, puis la reprotège ;
3. active le VGA sur le pont PCIe et sur la carte avec `setpci` ;
4. démarre le noyau sans `nomodeset`.

## Le BIOS vidéo n'est pas fourni

`vbios.bin` appartient à ses ayants droit (ATI/AMD, Apple) et dépend du matériel.
Ne le publiez pas et n'utilisez pas celui d'une autre machine.

## Crédits et licence

La méthode `loadbios` + `setpci` est connue des utilisateurs de Linux sur Mac. Ce
dépôt l'assemble en une procédure vérifiée et réversible. Réalisé par **k9** et
**Claude**. Licence [MIT](LICENSE), fourni sans garantie.
