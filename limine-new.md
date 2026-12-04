Below is a fresh-install procedure for the setup you specified: UEFI, AMD64, OpenRC, encrypted Btrfs root, and Limine. It targets /dev/nvme0n1 and will erase that disk. Double-check the device name before running the partitioning commands.

I’ve simplified the subvolume layout: the original guide split many directories into separate subvolumes without a clear need, making mounts and recovery more fragile. This version uses root, home, and snapshots, and keeps Portage’s working files on root. The important kernel fix is to install Dracut and enable sys-kernel/installkernel’s Dracut support; Gentoo’s distribution-kernel workflow relies on an initramfs generator being configured before installing the kernel. 
itsfoss.community
1


1. Partition, encrypt, and mount
Boot a Gentoo live environment in UEFI mode, connect to the network, and become root. Check the target device first:

```bash
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
```

Destructive: the following erases /dev/nvme0n1.

```bash
DISK=/dev/nvme0n1

sgdisk --zap-all "$DISK"
sgdisk -n 1:0:+1G -t 1:ef00 -c 1:EFI "$DISK"
sgdisk -n 2:0:0    -t 2:8309 -c 2:GentooLUKS "$DISK"
partprobe "$DISK"

mkfs.fat -F 32 -n GENTOOEFI "${DISK}p1"

cryptsetup luksFormat --type luks2 "${DISK}p2"
cryptsetup open "${DISK}p2" cryptroot

mkfs.btrfs -L GentooRoot /dev/mapper/cryptroot

mount /dev/mapper/cryptroot /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@snapshots
umount /mnt

mount -o noatime,compress=zstd,subvol=@ /dev/mapper/cryptroot /mnt
mkdir -p /mnt/{home,.snapshots,boot,efi}
mount -o noatime,compress=zstd,subvol=@home /dev/mapper/cryptroot /mnt/home
mount -o noatime,compress=zstd,subvol=@snapshots /dev/mapper/cryptroot /mnt/.snapshots
mount "${DISK}p1" /mnt/efi
```

This mounts the EFI System Partition at /efi inside the installed system. Limine’s EFI executable and the boot files it loads will live on that FAT partition.

2. Download and unpack Stage 3
Use the current AMD64 OpenRC Stage 3. The Gentoo download directory provides a latest-stage3-amd64-openrc.txt file; use it to obtain the current archive filename rather than relying on a hard-coded version. 
gentoo.org

```bash
cd /mnt
BASE=https://distfiles.gentoo.org/releases/amd64/autobuilds/current-stage3-amd64-openrc

STAGE3_PATH="$(awk '!/^#/ && /\.tar\.xz$/ {print $1; exit}' \
    < <(curl -fsSL "$BASE/latest-stage3-amd64-openrc.txt))"

test -n "$STAGE3_PATH" || {
    echo "Could not determine the Stage 3 archive name."
    exit 1
}

curl -fLO "$BASE/$STAGE3_PATH"
tar xpf "$(basename "$STAGE3_PATH")" \
    --xattrs-include='*.*' --numeric-owner -C /mnt
```


Set basic Portage options:

```bash
mkdir -p /mnt/etc/portage
cat > /mnt/etc/portage/make.conf <<'EOF'
COMMON_FLAGS="-O2 -pipe"
CFLAGS="${COMMON_FLAGS}"
CXXFLAGS="${COMMON_FLAGS}"
FCFLAGS="${COMMON_FLAGS}"
FFLAGS="${COMMON_FLAGS}"

MAKEOPTS="-j4"
USE="dist-kernel"
ACCEPT_LICENSE="*"
EOF

cp --dereference /etc/resolv.conf /mnt/etc/resolv.conf
```


Change MAKEOPTS if you know your machine has a different number of usable CPU threads; a conservative setting is safer during a first install.

3. Prepare and enter the chroot

```bash
mount --types proc /proc /mnt/proc
mount --rbind /sys /mnt/sys
mount --make-rslave /mnt/sys
mount --rbind /dev /mnt/dev
mount --make-rslave /mnt/dev
mount --rbind /run /mnt/run
mount --make-rslave /mnt/run

chroot /mnt /bin/bash
source /etc/profile
export PS1="(chroot) ${PS1}"
```


4. Configure Portage, Dracut, and the kernel
Inside the chroot:

```bash
emerge-webrsync
getuto
eselect profile list
```

Select an available AMD64 OpenRC profile from the list. Profile numbers can change, so don’t blindly reuse a number from another installation:

```bash
eselect profile set <number-for-an-amd64-openrc-profile>
```

Enable automatic initramfs generation for distribution kernels:

```bash
mkdir -p /etc/portage/package.use
cat > /etc/portage/package.use/installkernel <<'EOF'
sys-kernel/installkernel dracut -uki -systemd
EOF

emerge --ask --changed-use sys-kernel/installkernel sys-kernel/dracut
```


Configure Dracut inside the chroot, at /etc/dracut.conf.d/:

```bash
mkdir -p /etc/dracut.conf.d
cat > /etc/dracut.conf.d/gentoo.conf <<'EOF'
hostonly="no"
add_dracutmodules+=" crypt btrfs "
add_drivers+=" dm_crypt nvme btrfs "
force_drivers+=" dm_crypt btrfs "
EOF
```

Install the tools and kernel:

```bash
emerge --ask \
    sys-kernel/gentoo-kernel \
    sys-fs/btrfs-progs \
    sys-fs/cryptsetup \
    sys-boot/limine \
    sys-boot/efibootmgr \
    net-misc/networkmanager \
    app-admin/sudo
```


The exact sys-boot/limine version available may be keyworded for testing on AMD64. If Portage reports that a keyword is required, follow its displayed package-specific recommendation rather than accepting unstable keywords globally. 
gentoo.org

5. Install Limine and configure automatic kernel-file updates
Limine supports Linux boot entries, and its UEFI files must be on the EFI System Partition. The bootloader and its config should be installed consistently on that partition. 
GitHub

```bash
mkdir -p /efi/EFI/BOOT /efi/EFI/Gentoo
```

Locate the packaged Limine EFI binary rather than assuming a fixed path:


```bash
LIMINE_EFI="$(find /usr/share -type f -iname 'BOOTX64.EFI' -print -quit)"
test -n "$LIMINE_EFI" || {
    echo "Limine BOOTX64.EFI not found; inspect the installed Limine package."
    exit 1
}

cp "$LIMINE_EFI" /efi/EFI/BOOT/BOOTX64.EFI
cp "$LIMINE_EFI" /efi/EFI/Gentoo/limine.efi
```


Create the hook. It explicitly runs Dracut for each added kernel and copies the resulting pair to the EFI partition. It intentionally does not delete the shared boot files when an old kernel is removed.

```bash
mkdir -p /etc/kernel/install.d
cat > /etc/kernel/install.d/99-limine.install <<'EOF'
#!/bin/bash
set -euo pipefail

command="${1:-}"
version="${2:-}"
boot_dir="${3:-}"
kernel_image="${4:-}"
efi_dir=/efi/EFI/Gentoo

case "$command" in
    add)
        [[ -n "$version" && -n "$kernel_image" && -f "$kernel_image" ]] || {
            echo "Limine hook: missing kernel version or image: $kernel_image" >&2
            exit 1
        }
        [[ -d "/lib/modules/$version" ]] || {
            echo "Limine hook: modules for $version are missing" >&2
            exit 1
        }
        mountpoint -q /efi || {
            echo "Limine hook: /efi is not mounted" >&2
            exit 1
        }

        mkdir -p "$efi_dir"
        tmp_initrd="$efi_dir/initrd.new"
        tmp_kernel="$efi_dir/vmlinuz.new"
        rm -f "$tmp_initrd" "$tmp_kernel"

        dracut --force --kver "$version" "$tmp_initrd"
        [[ -s "$tmp_initrd" ]] || {
            echo "Limine hook: Dracut did not produce an initramfs" >&2
            exit 1
        }

        cp "$kernel_image" "$tmp_kernel"
        mv -f "$tmp_kernel" "$efi_dir/vmlinuz"
        mv -f "$tmp_initrd" "$efi_dir/initrd"
        echo "Limine files updated for kernel $version"
        ;;

    remove)
        echo "Keeping shared Limine kernel files in place."
        ;;

    *)
        echo "Limine hook: ignoring command '$command'"
        ;;
esac
EOF

chmod 0755 /etc/kernel/install.d/99-limine.install
```


Get the LUKS UUID and write the Limine config. The rd.luks.uuid value identifies the encrypted partition, while root=UUID identifies the Btrfs filesystem inside the opened mapper device.

```bash
LUKS_UUID="$(blkid -s UUID -o value /dev/nvme0n1p2)"
ROOT_UUID="$(blkid -s UUID -o value /dev/mapper/cryptroot)"

cat > /efi/EFI/BOOT/limine.conf <<EOF
timeout: 5

/Gentoo Linux
    protocol: linux
    kernel_path: boot():/EFI/Gentoo/vmlinuz
    module_path: boot():/EFI/Gentoo/initrd
    cmdline: rd.luks.uuid=luks-${LUKS_UUID} root=UUID=${ROOT_UUID} rootfstype=btrfs rootflags=subvol=@ rw
EOF
```


Also place a copy of the config beside the Gentoo Limine executable:

```bash
cp /efi/EFI/BOOT/limine.conf /efi/EFI/Gentoo/limine.conf
```

Register the fallback-path EFI executable in firmware:

```bash
efibootmgr --create \
    --disk /dev/nvme0n1 \
    --part 1 \
    --label "Gentoo Limine" \
    --loader '\EFI\BOOT\BOOTX64.EFI'
```

Limine’s config discovery can vary with the packaged version and installation layout. Before rebooting, verify the firmware entry, config, and referenced files are present on the ESP; the UEFI executable belongs under the EFI directory on the FAT partition. 

6. Configure fstab, hostname, locale, and services

```bash
ROOT_UUID="$(blkid -s UUID -o value /dev/mapper/cryptroot)"
EFI_UUID="$(blkid -s UUID -o value /dev/nvme0n1p1)"

cat > /etc/fstab <<EOF
UUID=${ROOT_UUID}  /            btrfs  noatime,compress=zstd,subvol=@          0 0
UUID=${ROOT_UUID}  /home        btrfs  noatime,compress=zstd,subvol=@home      0 0
UUID=${ROOT_UUID}  /.snapshots  btrfs  noatime,compress=zstd,subvol=@snapshots 0 0
UUID=${EFI_UUID}   /efi         vfat   umask=0077                              0 2
EOF

echo gentoo > /etc/hostname

echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
eselect locale set en_US.utf8
env-update
source /etc/profile

ln -sf /usr/share/zoneinfo/America/New_York /etc/localtime

rc-update add NetworkManager default
```

Set passwords and create a user:


```bash
passwd
useradd -m -s /bin/bash -G wheel,audio,video username
passwd username

mkdir -p /etc/sudoers.d
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/wheel
chmod 0440 /etc/sudoers.d/wheel
visudo -c
```

Replace username with the account name you want.

7. Check boot files, then reboot
Install the kernel if it wasn’t installed successfully already:

```bash
emerge --ask sys-kernel/gentoo-kernel
```

Verify that the hook created both files and that the config points to them:

```bash
ls -lh /efi/EFI/Gentoo/vmlinuz /efi/EFI/Gentoo/initrd
cat /efi/EFI/BOOT/limine.conf
```

Do not reboot unless both files exist and are non-empty. Then leave the chroot and unmount:

```bash
exit
umount -R /mnt
cryptsetup close cryptroot
reboot
```



