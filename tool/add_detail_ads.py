from pathlib import Path

def patch(path, old, new):
    p = Path(path)
    s = p.read_text(encoding='utf-8')
    if s.count(old) != 1:
        raise SystemExit('Detail ad anchor missing/nonunique: ' + path + ': ' + old[:80])
    p.write_text(s.replace(old, new, 1), encoding='utf-8')

def add_import(path, prefix=''):
    patch(path, "import 'package:flutter/material.dart';",
          "import 'package:flutter/material.dart';\nimport '" + prefix + "admob_banner.dart';")

# UMP generator runs before this script; keep its consent service.
Path('lib/widgets/admob_banner.dart').write_text(
    Path('tool/admob_banner_source.dart.txt').read_text(encoding='utf-8'), encoding='utf-8')

p = 'lib/widgets/place_detail_sheet.dart'
add_import(p)
patch(p, '    return ListView(\n      controller: widget.scrollController,',
      '    return Column(children: [\n      Expanded(child: ListView(\n      controller: widget.scrollController,')
patch(p, '      ],\n    );\n  }\n}\n',
      '      ],\n    )),\n      if (p.isApproved) const AdMobBanner(footer: true),\n    ]);\n  }\n}\n')
# Nearby food has its own route. Footer sits beneath the recommendation button.
p = 'lib/widgets/nearby_diningcode_section.dart'
add_import(p)
patch(p, '            label: const Text(\'내 맛집 추천하기\'),\n          ),\n        ),\n      ),',
      '            label: const Text(\'내 맛집 추천하기\'),\n          ),\n        ),\n      ),\n      const AdMobBanner(footer: true),')
p = 'lib/widgets/activity_insight_sheet.dart'
add_import(p)
patch(p, '          return _content(snapshot.data!);\n        })),\n      ])));',
      '          return _content(snapshot.data!);\n        })),\n        const AdMobBanner(footer: true),\n      ])));')
p = 'lib/widgets/activity_spot_review_sheet.dart'
add_import(p)
patch(p, '              if (!_loading && _error == null) ..._reviews.map(_reviewTile),\n            ])),',
      '              if (!_loading && _error == null) ..._reviews.map(_reviewTile),\n            ])),\n          if (!_composing && !_saving) const AdMobBanner(footer: true),')
p = 'lib/screens/vehicle_market_screen.dart'
add_import(p, '../widgets/')
patch(p, '        builder: (ctx, scroll) => ListView(\n          controller: scroll,',
      '        builder: (ctx, scroll) => Column(children: [\n          Expanded(child: ListView(\n          controller: scroll,')
patch(p, '          ],\n        ),\n      ),\n    );\n  }\n\n  @override\n  Widget build(BuildContext context) {',
      '          ],\n        )),\n          const AdMobBanner(footer: true),\n        ]),\n      ),\n    );\n  }\n\n  @override\n  Widget build(BuildContext context) {')
print('AdMob: foreground-only adaptive banners on place, food, leisure, review, and vehicle details.')
