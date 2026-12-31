Create a desktop launcher entry so your desktop’s search bar can find it. From the CrustyFin project folder, run:

```bash

mkdir -p ~/.local/share/applications
printf '[Desktop Entry]\nType=Application\nName=CrustyFin\nExec=%s/target/release/crustyfin\nTerminal=false\nCategories=Utility;\n' "$PWD" > ~/.local/share/applications/crustyfin.desktop
```
