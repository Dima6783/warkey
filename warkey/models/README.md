# Модели бойцов, оружия и предметов

Все исходные модели выпущены под [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/): их можно менять, раздавать и использовать в платных проектах, указывать авторов не требуется. Мы всё равно говорим им спасибо.

| Файл | Исходная модель | Автор |
|---|---|---|
| `swat.glb` | [SWAT](https://poly.pizza/m/Btfn3G5Xv4) | Quaternius |
| `adventurer.glb` | [Adventurer](https://poly.pizza/m/5EGWBMpuXq) | Quaternius |
| `hooded.glb` | [Hooded Adventurer](https://poly.pizza/m/y9KWOVG21R) | Quaternius |
| `cube.glb`, `skins/*.png` | [Blocky Characters 2.0](https://kenney.nl/assets/blocky-characters) | Kenney |

Оружие, `guns.glb`, всё от Quaternius:

| Имя | Исходная модель |
|---|---|
| `chizh` | [Pistol](https://poly.pizza/m/J3i9KDQ3kt) |
| `filin` | [Pistol](https://poly.pizza/m/Jyn9qex4ba) |
| `osa` | [Submachine Gun](https://poly.pizza/m/7ehatxr7FY) |
| `bobr` | [Shotgun](https://poly.pizza/m/DcNE0HVdW8) |
| `vyp` | [Assault Rifle](https://poly.pizza/m/Bgvuu4CUMV) |
| `kryazh` | [Assault Rifle](https://poly.pizza/m/K2lXTYFSLC) |
| `tsaplya` | [Sniper Rifle](https://poly.pizza/m/ASOMZIErq3) |
| `nozh` | [Bayonet](https://poly.pizza/m/D81P2smzCy) |
| `he` | [Grenade](https://poly.pizza/m/xnuUzBTsUg) |
| `smoke` | [Fire Grenade](https://poly.pizza/m/XUmfh7lPiP) |

Предметы, `props.glb`:

| Имя | Исходная модель | Автор |
|---|---|---|
| `crate` | [Crate](https://poly.pizza/m/NlXe0ZJGUd) | Quaternius |
| `box` | [Container Small](https://poly.pizza/m/B79i6fHgVU) | Quaternius |
| `chest` | [Chest](https://poly.pizza/m/vXaxy7ortM) | Quaternius |
| `container`, `container2` | [Container Red](https://poly.pizza/m/vzzCNUB6Zn), [Container Green](https://poly.pizza/m/h5RUr3vlcS) | Quaternius |
| `barrel` | [Exploding Barrel](https://poly.pizza/m/1orHe0kCc1) | Quaternius |
| `window` | [Window Small](https://poly.pizza/m/n88WAcjzTv) | Quaternius |
| `bomb` | [Landmine](https://poly.pizza/m/PtqkseZo9O) | Quaternius |
| `door` | [Doorway](https://poly.pizza/m/NjrIKzZLYv) | Kenney |
| `lamp` | [Lamp Wall](https://poly.pizza/m/74FEuNrLJ5) | Kenney |

`arms.glb`: руки для вида от первого лица, вырезаны из моделей бойцов.

Что изменено: цвета команд, общий скелет из 15 костей, пальцы сжаты, встроенные анимации и меч убраны. Это делает `tools/bake_models.py`.

Цвета вершин записаны в sRGB, поэтому в других программах модели выглядят светлее, чем в игре.
