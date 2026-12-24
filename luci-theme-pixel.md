if this command fails:

```bash
wget https://github.com/Trendorin/luci-theme-pixel/releases/latest/download/luci-theme-pixel.apk

```


download the file and move to /downloads/

```bash
 scp -O ~/Downloads/luci-theme-pixel.apk root@192.168.1.1:/tmp/
 ```
Install the Package:

```bash
cd /tmp
apk add --allow-untrusted luci-theme-pixel.apk
```

In case of openwrt attended sysupgrade failure due to luci-theme package:

Delete the luci-theme and upgrade, then reinstall the theme with the above commands:

```bash
apk del luci-theme-pixel
```