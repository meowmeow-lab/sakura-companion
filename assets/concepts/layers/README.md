# Sakura layered sprite drafts

These transparent PNGs were extracted from `../小樱1.png` with the Lingzhi image-edit endpoint. Every file keeps the original canvas alignment so the layers can be composited in Godot.

| File | Intended layer |
|---|---|
| `head.png` | head, face, hair and top accessory |
| `dress.png` | torso, bow, puffed dress and mascot |
| `wings.png` | left and right wings |
| `staff_effects.png` | bird-headed staff, stars and hearts |

These are first-pass AI extractions. Before final rigging, inspect overlapping pixels and manually clean any hidden edges. The current default scene continues to use `assets/concepts/sakura-pet-clean.png` until the layer pack is verified in a composite preview.
