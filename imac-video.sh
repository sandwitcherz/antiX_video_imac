#!/bin/bash
# imac-video.sh - pilote video radeon sur iMac 2006 (EFI 32 bits) sous Linux.
#
# Au demarrage EFI, le noyau ne trouve pas le BIOS de la carte graphique
# ("Unable to locate a BIOS ROM") et l'ecran reste noir sans "nomodeset".
# Ce script copie le BIOS de VOTRE carte (depuis un demarrage en mode BIOS),
# puis ajoute une entree GRUB qui le recharge a chaque demarrage.
#
# MIT License - 2026 k9 & Claude
set -euo pipefail
export LC_ALL=C

VERSION=1.0
VBIOS=/boot/vbios.bin
VBIOS_COPY=/root/vbios.bin
ENTRY=/etc/grub.d/09_imac_video
ENTRY_ID=imac-video
DEFAULTS=/etc/default/grub
GRUB_CFG=/boot/grub/grub.cfg
BEGIN_MARK="# >>> imac-video >>>"
END_MARK="# <<< imac-video <<<"

TITLE="antiX Linux Mac Edition par Claude & k9"
KERNEL=""
OUTPUT=/root/imac-bios.iso
BURN=""
MAKE_DEFAULT=0
DRY_RUN=0
FORCE=0

die()  { echo "ERREUR : $*" >&2; exit 1; }
info() { echo "==> $*"; }
need() { command -v "$1" >/dev/null 2>&1 || die "commande absente : $1 ($2)"; }

usage() {
    cat <<USAGE
imac-video.sh $VERSION - usage (en root) :

  imac-video.sh check                       etat de la machine (ne modifie rien)
  imac-video.sh make-cd [--burn /dev/sr0]   fabrique le disque de demarrage "mode BIOS"
  imac-video.sh dump                        copie le BIOS video (apres demarrage sur ce disque)
  imac-video.sh install                     ajoute une entree GRUB de TEST
  imac-video.sh install --default           ... et en fait le demarrage par defaut
  imac-video.sh uninstall                   retire l'entree

options :
  --kernel VERSION   noyau a utiliser (defaut : celui en cours, $(uname -r))
  --title "NOM"      nom de l'entree dans le menu
  --output FICHIER   image creee par make-cd (defaut : $OUTPUT)
  --dry-run          install : affiche l'entree sans rien ecrire
  --force            continue sur un materiel non teste (a vos risques)
USAGE
}

# ---------------------------------------------------------------- materiel
pci_id() { cat "/sys/bus/pci/devices/$1/vendor" "/sys/bus/pci/devices/$1/device" 2>/dev/null | sed 's/^0x//' | paste -sd: -; }

find_gpu() {
    local d
    for d in /sys/bus/pci/devices/*; do
        [ "$(cat "$d/vendor")" = 0x1002 ] || continue
        case "$(cat "$d/class")" in 0x03*) basename "$d"; return 0;; esac
    done
    return 1
}

detect() {
    MODEL=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo inconnu)
    GPU=$(find_gpu) || die "aucune carte graphique ATI/AMD trouvee"
    BRIDGE=$(basename "$(dirname "$(readlink -f "/sys/bus/pci/devices/$GPU")")")
    HOST_ID=$(pci_id 0000:00:00.0)
    GPU_ID=$(pci_id "$GPU")
    case "$BRIDGE" in 0000:*) ;; *) die "pont PCIe introuvable pour $GPU";; esac
}

check_hardware() {
    detect
    # Les registres PAM utilises (0x91, 0x92) sont propres au chipset Intel 945.
    if [ "$HOST_ID" != "8086:27a0" ]; then
        [ "$FORCE" = 1 ] || die "chipset $HOST_ID non pris en charge (attendu 8086:27a0, Intel 945). --force pour passer outre."
        echo "ATTENTION : chipset $HOST_ID non teste." >&2
    fi
    if [ "$MODEL" != "iMac5,1" ]; then
        echo "ATTENTION : teste uniquement sur iMac5,1 (ici : $MODEL)." >&2
    fi
}

efi_bits() { cat /sys/firmware/efi/fw_platform_size 2>/dev/null || echo 0; }

# Verifie une image de BIOS video : signature, taille, somme de controle, ATOM.
valid_vbios() {
    local f=$1 sig blocks size sum
    [ -s "$f" ] || return 1
    sig=$(head -c 2 "$f" | od -An -tx1 | tr -d ' \n')
    [ "$sig" = 55aa ] || return 1
    blocks=$(od -An -tu1 -j2 -N1 "$f" | tr -d ' ')
    size=$((blocks * 512))
    [ "$size" -gt 0 ] && [ "$(stat -c %s "$f")" -ge "$size" ] || return 1
    sum=$(head -c "$size" "$f" | od -An -tu1 -v | awk '{for (i = 1; i <= NF; i++) s += $i} END {print s % 256}')
    [ "$sum" = 0 ] || return 1
    grep -qa ATOM "$f"
}

kernel_files() {
    KERNEL=${KERNEL:-$(uname -r)}
    VMLINUZ=/boot/vmlinuz-$KERNEL
    INITRD=/boot/initrd.img-$KERNEL
    [ -f "$VMLINUZ" ] || die "noyau introuvable : $VMLINUZ"
    [ -f "$INITRD" ] || die "initrd introuvable : $INITRD"
}

# Options du noyau actuel, sans nomodeset ni quiet.
kernel_options() {
    local o out=""
    for o in $(cat /proc/cmdline); do
        case "$o" in
            BOOT_IMAGE=*|initrd=*|root=*|ro|rw|nomodeset|quiet) ;;
            *) out="$out $o" ;;
        esac
    done
    echo "${out# }"
}

root_arg() {
    local u
    u=$(findmnt -no UUID /) || true
    [ -n "$u" ] || die "UUID de la partition racine introuvable"
    echo "root=UUID=$u"
}

# ---------------------------------------------------------------- commandes
cmd_check() {
    detect
    echo "modele            : $MODEL"
    echo "carte graphique   : $GPU [$GPU_ID] derriere $BRIDGE"
    echo "chipset           : $HOST_ID $([ "$HOST_ID" = 8086:27a0 ] && echo '(Intel 945 : pris en charge)' || echo '(non teste)')"
    case "$(efi_bits)" in
        0) echo "demarrage         : mode BIOS (la commande 'dump' est possible)" ;;
        *) echo "demarrage         : EFI $(efi_bits) bits" ;;
    esac
    echo "noyau             : $(uname -r)"
    echo "options noyau     : $(cat /proc/cmdline)"
    echo "pilote en service : $([ -e /dev/dri/card0 ] && echo 'radeon (KMS actif)' || echo 'aucun (affichage de base)')"
    for f in "$VBIOS_COPY" "$VBIOS"; do
        [ -e "$f" ] && echo "$f : $(valid_vbios "$f" && echo valide || echo INVALIDE)"
    done
    [ -f "$ENTRY" ] && echo "entree GRUB       : installee" || echo "entree GRUB       : absente"
    return 0
}

cmd_make_cd() {
    need grub-mkrescue "paquet grub-common"
    need xorriso "paquet xorriso"
    [ -d /usr/lib/grub/i386-pc ] || die "paquet grub-pc-bin necessaire"
    check_hardware
    kernel_files
    local work
    work=$(mktemp -d)
    # shellcheck disable=SC2064
    trap "rm -rf '$work'" EXIT
    mkdir -p "$work/boot/grub"
    cp "$VMLINUZ" "$work/boot/vmlinuz"
    cp "$INITRD" "$work/boot/initrd.img"
    cat > "$work/boot/grub/grub.cfg" <<CFG
set timeout=5
set default=0
menuentry "Linux en mode BIOS (copie du BIOS video)" {
    linux /boot/vmlinuz $(root_arg) ro nomodeset $(kernel_options)
    initrd /boot/initrd.img
}
CFG
    grub-mkrescue -d /usr/lib/grub/i386-pc -o "$OUTPUT" "$work" >/dev/null 2>&1 || die "creation de l'image impossible"
    info "image creee : $OUTPUT ($(du -h "$OUTPUT" | cut -f1))"
    if [ -n "$BURN" ]; then
        need growisofs "paquet growisofs"
        [ -b "$BURN" ] || die "lecteur introuvable : $BURN"
        read -r -p "Graver sur $BURN (disque VIERGE) ? Tapez oui : " rep
        [ "$rep" = oui ] || die "abandon"
        growisofs -use-the-force-luke=notray -dvd-compat -Z "$BURN=$OUTPUT"
        info "disque grave."
    else
        info "gravez cette image sur un CD-R/DVD-R, ou relancez avec --burn /dev/sr0"
    fi
    echo
    echo "Ensuite : redemarrez avec le disque, maintenez la touche Option (Alt),"
    echo "choisissez le disque (souvent nomme 'Windows'), puis lancez : $0 dump"
}

cmd_dump() {
    check_hardware
    [ "$(efi_bits)" = 0 ] || die "demarrage EFI : redemarrez sur le disque cree par make-cd (touche Option)."
    local tmp blocks
    tmp=$(mktemp)
    # shellcheck disable=SC2064
    trap "rm -f '$tmp'" EXIT
    [ "$(dd if=/dev/mem bs=512 skip=$((0xC0000 / 512)) count=1 2>/dev/null | head -c 2 | od -An -tx1 | tr -d ' \n')" = 55aa ] \
        || die "aucun BIOS video a l'adresse 0xC0000"
    blocks=$(dd if=/dev/mem bs=512 skip=$((0xC0000 / 512)) count=1 2>/dev/null | od -An -tu1 -j2 -N1 | tr -d ' ')
    dd if=/dev/mem of="$tmp" bs=512 skip=$((0xC0000 / 512)) count="$blocks" 2>/dev/null
    valid_vbios "$tmp" || die "copie invalide (signature, somme de controle ou ATOM)"
    install -m 600 "$tmp" "$VBIOS_COPY"
    info "BIOS video copie : $VBIOS_COPY ($(stat -c %s "$VBIOS_COPY") octets)"
    echo "Redemarrez normalement (sans le disque), puis lancez : $0 install"
}

build_entry() {
    local boot_uuid dir
    boot_uuid=$(grub-probe --target=fs_uuid /boot) || die "partition de /boot introuvable"
    dir=$(grub-mkrelpath /boot)
    local title=${TITLE//\'/}
    local bridge=${BRIDGE#0000:} gpu=${GPU#0000:}
    cat <<ENTRY
#!/bin/sh
exec tail -n +3 \$0
menuentry '$title' --id $ENTRY_ID {
    insmod part_gpt
    insmod ext2
    search --no-floppy --fs-uuid --set=root $boot_uuid
    insmod setpci
    insmod loadbios
    # chipset Intel 945 : rendre C0000-CFFFF inscriptible, copier le BIOS video, reproteger
    setpci -s 00:00.0 91.b=33
    setpci -s 00:00.0 92.b=33
    loadbios $dir/vbios.bin
    setpci -s 00:00.0 91.b=11
    setpci -s 00:00.0 92.b=11
    # activer le VGA sur le pont PCIe et sur la carte
    setpci -s $bridge 3e.b=8
    setpci -s $gpu 04.b=7
    linux $dir/vmlinuz-$KERNEL $(root_arg) ro $(kernel_options)
    initrd $dir/initrd.img-$KERNEL
}
ENTRY
}

remove_default_block() { sed -i "/^$BEGIN_MARK\$/,/^$END_MARK\$/d" "$DEFAULTS"; }

apply_grub() {
    local log
    log=$(mktemp)
    if update-grub >"$log" 2>&1 && grub-script-check "$GRUB_CFG"; then rm -f "$log"; return 0; fi
    tail -5 "$log" >&2; rm -f "$log"; return 1
}

cmd_install() {
    need grub-probe "paquet grub-common"
    check_hardware
    kernel_files
    if [ "$DRY_RUN" = 1 ]; then build_entry; return 0; fi
    [ "$(efi_bits)" = 32 ] || [ "$FORCE" = 1 ] || die "prevu pour un demarrage EFI 32 bits (ici : $(efi_bits))"
    need update-grub "paquet grub2-common"
    local m
    for m in loadbios setpci; do
        [ -f "/boot/grub/i386-efi/$m.mod" ] || [ "$FORCE" = 1 ] || die "module GRUB manquant : /boot/grub/i386-efi/$m.mod"
    done
    local src=$VBIOS_COPY
    valid_vbios "$src" || src=$VBIOS
    valid_vbios "$src" || die "pas de BIOS video valide : lancez d'abord make-cd puis dump"

    local backup
    backup=/root/imac-video-sauvegarde-$(date +%Y%m%d-%H%M%S)
    mkdir -p "$backup"
    cp "$DEFAULTS" "$backup/grub.default"
    cp "$GRUB_CFG" "$backup/grub.cfg"
    [ -f "$ENTRY" ] && cp "$ENTRY" "$backup/entree"

    [ "$src" = "$VBIOS" ] || install -m 644 "$src" "$VBIOS"
    build_entry > "$ENTRY"
    chmod 755 "$ENTRY"
    remove_default_block
    if [ "$MAKE_DEFAULT" = 1 ]; then
        printf '%s\nGRUB_DEFAULT="%s"\n%s\n' "$BEGIN_MARK" "$ENTRY_ID" "$END_MARK" >> "$DEFAULTS"
    fi
    if ! apply_grub || ! grep -q -- "--id $ENTRY_ID" "$GRUB_CFG" \
        || { [ "$MAKE_DEFAULT" = 1 ] && ! grep -q "set default=\"$ENTRY_ID\"" "$GRUB_CFG"; }; then
        cp "$backup/grub.default" "$DEFAULTS"
        cp "$backup/grub.cfg" "$GRUB_CFG"
        if [ -f "$backup/entree" ]; then cp "$backup/entree" "$ENTRY"; else rm -f "$ENTRY"; fi
        die "mise a jour de GRUB impossible : configuration precedente remise"
    fi
    info "entree ajoutee : $TITLE (noyau $KERNEL)"
    info "sauvegarde : $backup"
    if [ "$MAKE_DEFAULT" = 1 ]; then
        info "elle demarre par defaut ; les anciennes entrees restent dans le menu."
    else
        echo "Redemarrez et CHOISISSEZ cette entree. Si tout va bien : $0 install --default"
    fi
}

cmd_uninstall() {
    need update-grub "paquet grub2-common"
    rm -f "$ENTRY"
    remove_default_block
    apply_grub || die "update-grub a echoue"
    info "entree retiree ($VBIOS conserve)."
}

# ---------------------------------------------------------------- principal
CMD=${1:-}
[ $# -gt 0 ] && shift
while [ $# -gt 0 ]; do
    case "$1" in
        --kernel)  KERNEL=${2:?version manquante}; shift 2 ;;
        --title)   TITLE=${2:?nom manquant}; shift 2 ;;
        --output)  OUTPUT=${2:?fichier manquant}; shift 2 ;;
        --burn)    BURN=${2:?lecteur manquant}; shift 2 ;;
        --default) MAKE_DEFAULT=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        --force)   FORCE=1; shift ;;
        *) die "option inconnue : $1" ;;
    esac
done

case "$CMD" in
    check|make-cd|dump|install|uninstall)
        [ "$(id -u)" = 0 ] || die "a lancer en root (sudo)"
        "cmd_${CMD//-/_}" ;;
    ""|-h|--help|help) usage ;;
    *) usage; exit 1 ;;
esac
