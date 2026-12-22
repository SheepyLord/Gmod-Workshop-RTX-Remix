# Reviewing a character's textures before generating

MMD sheets are shared atlases: one cloth sheet can hold dozens of materials, with metal fittings, gems and skin (the neck)
among them. Remix replaces per texture hash, so the review decides what each texel of each sheet is.

## Steps

0. **Game maps first.** List the files beside the PMX and in its folders (`AONMPB\`, `other tex\`, `法贴\`). Game rips bring
   maps the PMX does not name: Wuthering Waves `T_*_N`, `_ID`, `_HM`; Arknights: Endfield `_N`, `_P`, `_E`; Silver Palace
   `_N`, `_MRA`, `_E`. The RTX fixes already turn those into PBR in the game ([runtime-notes.md](runtime-notes.md), "Imported
   game PBR"): look at the character there and open that page before you decide. rpai is for what the user asks beyond the
   game maps, or for sheets without any; its material replaces ToPBR's for that sheet.
1. **Inventory.** Which textures the PMX names and which of them exist (a missing one is skipped: `source image missing`).
   Files it does not name (alternate copies, sphere maps, loose normal maps) are not processed. Process only the textures
   the user means.
2. **Run `rpai hashes`, then `rpai generate`** once with the chosen style. Read `work/<key>/classes.json` (class and reason
   per material), `masks/<texture key>_classes.png` (classes over the albedo) and `preview.jpg`.
3. **Outline the UV islands per material:** each material's triangles in a colour of its own over the raw sheet
   (`rpai.pmx.read_pmx`, `model.material_triangles(material)`, `model.uv`). It shows, for example, which island of a face
   sheet is 目 (iris), 白目 (eye white) and 目光 (highlight).
4. **Judge colours on the raw sheet**, not on the tinted class preview.
5. **Decide per material and region:**
   - A wrong class from a name: pin it, `"_materials": {"38": "metal"}` (0-based PMX index).
   - Paint that is another material (gold trim on cloth): a region rule.
   - One material that is many things (game rips): profile its UV islands first, per island the share of skin, gold, purple
     and white texels and the centre on the body (`uvmask.islands`). Then island rules in order: skin, gold, what sits inside
     the gold.
   - **Look at what every metal material covers.** Ornaments named "jewelry" may be white petals, and a metal earring may
     hold a pearl: both came out as dark chrome. Split them off with a pin or a rule (`within: ["metal"]`, low saturation,
     high value, a dielectric class).
   - A normal map from the game or the author: the sheet's `normal_map`, with its classes at `normal` 1.0. Read its log line,
     which names the measured convention.
   - A part that glows: a class with an `emissive` of its own (tool README, "A part that glows").
   - A sheet that needs its full resolution (fine mesh, small UV cells): `"max_size": "source"`.
   - Hidden parts have no live hash until they are shown (`scripts/reveal_hashes.py`). Painted shadows (目影, 发影) are never
     drawn in RTX sessions and need no PBR.
6. **Write it down** in the per-model preset's `doc`: the character's own name first (SKILL.md, "Names"), then what each part
   is and why each pin and rule is there. A longer analysis lies with the package or the user's model folder, not in the
   skill.

## An example, shortened

One character's review as a table of texture, content and decision; the reasons went into the preset's `doc`.

| Texture | What it holds | Decision |
| --- | --- | --- |
| `Body.png` 2048 | skin atlas, pale with soft pink shading in the joints | skin: left to Remix |
| `Body normal.png` | a faint normal map the PMX does not name (1.0 degree mean tilt, no measurable convention) | not used |
| `衣.png` 2048 | bodice with gold trim, petals, a dress with a gold border, a jade bar, the neck | cloth; the jade bar pinned to gem; the neck skin by its sphere map; gold trim to metal (region rule) |
| `衣2.png` 2048 | embroidered skirt, a bronze gong, gold ornaments, a lacquer mallet, boots | cloth; gong and ornaments metal; the mallet pinned to leather (glossy lacquer); boots leather; embroidery to metal |
| `siwa.png` 2048 | sheer nylon: tights, toes, gloves | stockings; the gloves pinned |
| `髪.png` | hair strands | hair |
| `颜.png` 1024 | face, iris, eye whites, highlight, lashes, brows, mouth, teeth, tongue | the face classes by name |
| `颜赤.png`, `灰.jpg`, `sita.png` | blush, a grey eye shadow, a tongue: byte-identical to another model's | that model's layer owns the hashes |
| untextured heels | the engine's shared white texture | never replaced: every untextured surface uses it |

## The name rules (`classify.py`)

Rules match Chinese and Japanese substrings and whole English words, and the first match wins. The material's name decides
first, then its English name, its sphere map (a skin matcap marks a neck on a clothes sheet) and last the texture's name. In
their order: gem (宝石 before metal, so that 耳环宝石 is no metal), metal (金属, 链, 环, 扣, 首饰), glass and glasses, leather
(眼罩, 项圈, 鞋, 靴), garments that contain a body part's character (手套, 胸罩, 绳, 腿带), eye parts (目光, 白目, 眉, 睫, 目,
瞳), rubber, mouth, nail, face, hair, stockings, skin, cloth.

- **Names that mislead** and need a pin: a satin wrist cuff 手环 (metal by 环), a face mask 口罩 (mouth by 口), halo flowers
  光环花 (metal), a neck on an outfit atlas, `Bodysuit` and `Top` on a sheet named 体 (skin), horns and head gear on the hair
  sheet (hard parts: leather, since there is no plastic class).
- Add a word to `classify.py` when a new model's naming misses, and check that existing models still classify the same.
