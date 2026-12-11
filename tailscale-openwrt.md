
```bask
apk add curl

apk add tailscale
```
Next, register openwrt router from tailscale dashboard as new server and run the install script command without the `curl -fsSL ***`, since we already have tailscale setup. Use only the command as shwon below in openwrt router ssh:

```bash
tailscale up --auth-key=tskey-auth-************
```


Finally, copy and paste the firewall rules in the ssh terminal.


⌨️ ONE-SHOT FIREWALL COMMANDS:

```bash
uci set firewall.tailscale='zone'
uci set firewall.tailscale.name='tailscale'
uci set firewall.tailscale.input='ACCEPT'
uci set firewall.tailscale.output='ACCEPT'
uci set firewall.tailscale.forward='ACCEPT'
uci -q delete firewall.tailscale.device
uci add_list firewall.tailscale.device='tailscale0'

uci set firewall.ts_to_lan='forwarding'
uci set firewall.ts_to_lan.src='tailscale'
uci set firewall.ts_to_lan.dest='lan'

uci set firewall.lan_to_ts='forwarding'
uci set firewall.lan_to_ts.src='lan'
uci set firewall.lan_to_ts.dest='tailscale'

for z in $(uci show firewall | grep "=zone" | cut -d'.' -f2 | cut -d'=' -f1); do
  [ "$(uci -q get firewall.$z.name)" = "lan" ] && uci set firewall.$z.masq='1'
done

uci commit firewall
/etc/init.d/firewall restart
```

