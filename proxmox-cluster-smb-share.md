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