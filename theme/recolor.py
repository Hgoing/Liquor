# Windows 11 light palette and corner radii for the copied Wine light theme sources.
import re, sys, glob, os
d = sys.argv[1]
svg_map = {
    '#aeaeae': '#c8c8c8', '#3096fa': '#0067c0', '#2979ff': '#005fb8', '#0091ea': '#0067c0',
    '#e3f2fd': '#eef4fb', '#bbdefb': '#cce4f7', '#b3e5fc': '#cce4f7', '#e1f5fe': '#eef4fb',
    '#ff1744': '#e81123', '#d50000': '#c42b1c', '#f5f5f5': '#f3f3f3',
}
round2 = re.compile(r'(checkbox|combobox|edit_border|commandlink|toolbar_buttons|tooltip|groupbox)')
def scale(m): return '%s="%g"' % (m.group(1), float(m.group(2)) * 2)
for f in glob.glob(os.path.join(d, '*.svg')):
    s = open(f).read()
    s = re.sub(r'#[0-9a-fA-F]{6}', lambda m: svg_map.get(m.group(0).lower(), m.group(0)), s)
    if round2.search(os.path.basename(f)):
        s = re.sub(r'\b(rx|ry)="([0-9.]+)"', scale, s)
    open(f, 'w').write(s)
# Push button, Windows 11 style: neutral states, accent only for the default button.
b = os.path.join(d, 'blue_button.svg')
s = open(b).read()
states = [('#fdfdfd', '#d0d0d0'), ('#f6f6f6', '#d0d0d0'), ('#f0f0f0', '#d6d6d6'),
          ('#f5f5f5', '#e0e0e0'), ('#005fb8', '#005fb8'), ('#1a6fc0', '#1a6fc0')]
ys = ['1.3236', '7.409', '13.494', '19.58', '25.665', '31.751']
body = ''.join('<rect x="40.849" y="%s" width="5.5563" height="5.8208" rx="1.0583" ry="1.0583" fill="%s" stroke="%s"/>' % (y, f, st)
               for y, (f, st) in zip(ys, states))
s = re.sub(r'<g transform=.*</g>\s*</svg>', '<g transform="translate(-40.717 -1.1913)" stroke-width=".26458">' + body + '</g>\n</svg>', s, flags=re.S)
open(b, 'w').write(s)
r = os.path.join(d, 'light.rc')
s = open(r).read()
for a, c in [('48 150 250', '0 103 192'), ('41 121 255', '0 95 184'), ('174 174 174', '200 200 200'),
             ('245 245 245', '243 243 243'), ('Tahoma, 8', 'Segoe UI, 9'),
             ('DisplayName = Light', 'DisplayName = WinPC'), ('ToolTip = Light Visual Style', 'ToolTip = WinPC Visual Style'),
             ('"Light Theme"', '"WinPC Theme"')]:
    s = s.replace(a, c)
s = s.replace('"[Button.Pushbutton(Pressed)]\\r\\n"\n"TextColor = 255 255 255\\r\\n"',
              '"[Button.Pushbutton(Pressed)]\\r\\n"\n"TextColor = 90 90 90\\r\\n"\n\n"[Button.Pushbutton(Defaulted)]\\r\\n"\n"TextColor = 255 255 255\\r\\n"')
assert 'Pushbutton(Defaulted)' in s
open(r, 'w').write(s)
