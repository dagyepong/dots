Run this in root shell of the cluster where jellyfin lxc is not in the jellyfin lxc shell(Thinkcenter M80Q)
On root@pve, install cifs-utils if needed, then mount the real Samba share name (you used media):

```bash

apt install cifs-utils
mkdir -p /mnt/media
```
Create a credentials file on pve (replace the placeholders; don’t paste your password here):

```bash
install -m 600 /dev/null /root/.smb-media
nano /root/.smb-media
```

Put these lines in it:

```bash

username=YOUR_SAMBA_USERNAME
password=YOUR_SAMBA_PASSWORD
```

Test-mount the share, replacing SHARENAME(media in my case) with the configured Samba share name:


```bash
mount -t cifs //192.168.1.180/media /mnt/media \
  -o credentials=/root/.smb-media,vers=3.0,ro
```
Check that ls /mnt/media shows your files. If it does, bind it into Jellyfin LXC 101: (After adding mountpoint in fileserver lxc in the other node):

```bash
pct set 101 --mp0 /mnt/media,mp=/media,ro=1
```

Restart Jellyfin LXC 101 if necessary, then check:

```bash
pct exec 101 -- ls /media
```





Share the Jellyfin disk with the Fileserver LXC
This setup exports the media directory on the Jellyfin LXC’s disk over Samba, mounts that share on the Proxmox host running the Fileserver LXC, then bind-mounts it into the Fileserver LXC. Proxmox bind mounts pass a host directory into a container; they don’t copy or sync data

1. Configure the share in the Jellyfin LXC
Run these commands inside root@jellyfin. Create a dedicated directory, leaving lost+found alone:

```bash

mkdir -p /mnt/stuff/media
chown jellyfin:jellyfin /mnt/stuff/media
chmod 2770 /mnt/stuff/media
```

Add a Samba password for the existing Linux account:

```bash
smbpasswd -a jellyfin
```

Add this share section to /etc/samba/smb.conf:

```ini
[pve-media]
   path = /mnt/stuff/media
   browseable = yes
   read only = no
   valid users = jellyfin
   create mask = 0660
   directory mask = 02770
```

Check the configuration and restart Samba:

```bash
testparm
systemctl restart smbd
systemctl status smbd --no-pager
```

2. Mount the share on the Fileserver’s Proxmox host
Run these commands on root@node—not inside either LXC. Install the CIFS tools and make the mount directory:

```bash

apt update
apt install cifs-utils
mkdir -p /mnt/from-jellyfin
```

Create a protected credentials file:

```bash
install -m 600 /dev/null /root/.smb-jellyfin
nano /root/.smb-jellyfin
```

Enter the Samba username and the password you set with smbpasswd:

```bash
username=jellyfin
password=YOUR_SAMBA_PASSWORD
```

Mount the share and confirm you can see its contents:

```bash
mount -t cifs //192.168.1.154/pve-media /mnt/from-jellyfin \
  -o credentials=/root/.smb-jellyfin,vers=3.0

ls -la /mnt/from-jellyfin
```

The SMB path uses the share name (pve-media), not the directory path (/mnt/stuff/media).

3. Pass it into the Fileserver LXC
On root@node, replace <FILESERVER_CTID> with the Fileserver container’s actual ID:

```bash
pct set <FILESERVER_CTID> --mp0 /mnt/from-jellyfin,mp=/mnt/from-jellyfin
```


if mp0 is already in use, choose another unused mount-point slot, such as mp1. Restart the Fileserver LXC if needed, then check inside it:

```bash
ls -la /mnt/from-jellyfin
```

You can now add /mnt/from-jellyfin as a Samba share in the Fileserver LXC if you want to reach this disk through the Fileserver’s existing Samba service. Keep this as a separate share from the Fileserver’s existing media share to avoid creating a circular share.

After a reboot: the manual CIFS mount on node won’t necessarily return automatically. Set it up as a persistent host mount only after confirming the manual setup works, and verify the mount is active before starting the Fileserver LXC. Don’t share the Samba password in chat.

Note: You have to add mountpoint in jellyfin  with /mnt/stuff before doing everything above

Tailscale in Proxmox Lxc

the LXC doesn’t have access to /dev/net/tun, which Tailscale needs for its normal network interface. Add the device from the Proxmox host, not from inside the container.

On the Proxmox host, replace <CTID> with your container’s numeric ID:

```bash

pct set <CTID> --dev0 /dev/net/tun
```

Then restart the container. In the Proxmox UI, you can do the same under the container’s Resources → Add → Device Passthrough, with /dev/net/tun as the device path. 
tailscale.com

Back inside the LXC, verify the device is present and restart Tailscale:

```bash

ls -l /dev/net/tun
systemctl reset-failed tailscaled
systemctl restart tailscaled
systemctl status tailscaled --no-pager
tailscale up
```