#!/bin/bash
# Makes the slides and settings of ProPre2.0 on this Mac the ones that a new Mac starts with (timers.json and
# starter-settings.json in this folder). They are part of the app from the next time it is built.
# Phones, linked Macs, the chosen screen and anything half typed stay private: they are not copied.
cd "$(dirname "$0")" || exit 1
/usr/bin/python3 - "${PROPRE_SUPPORT:-$HOME/Library/Application Support/ProPre2.0}" <<'PY' || exit 1
import json, sys
mine = json.load(open(sys.argv[1] + '/timers.json'))
slides = mine['timers']
json.dump({'next_id': mine['next_id'], 'services': mine['services'], 'timers': slides}, open('timers.json', 'w'), indent=2, ensure_ascii=False, sort_keys=True)
kept = json.load(open(sys.argv[1] + '/dashboard.json'))
out = {k: kept[k] for k in ('propre_slide_size', 'propre_side_width', 'propre_free_order', 'propre_templates', 'propre_keys') if k in kept}
ids = [t['id'] for t in slides]
order = [i for i in json.loads(kept.get('propre_control_order', '[]')) if i in ids]
out['propre_control_order'] = json.dumps(order + [i for i in ids if i not in order])
json.dump(out, open('starter-settings.json', 'w'), indent=2, ensure_ascii=False, sort_keys=True)
print(f"A new Mac now starts with your {len(slides)} slides in {len(mine['services'])} tab(s), and your settings.")
PY
[ -t 0 ] && read -r -p "Press Enter to close..."
exit 0
