"""tools/part.py, on made-up tickets in a temporary folder: no vault, no browser, no network. Run from anywhere:
python3 tools/part_check.py
  1. a part prints the title, the Status, Screens and Drawings opened lines (with the list under one), the
     Blocked by entries that name it (its own, and a part that waits on it) and the ones that name no part, the lines under Parts that hold for every part, its own part,
     the boxes for every part and its own boxes; each line byte for byte as the ticket has it, in the ticket's order
  2. nothing of another part is printed, and no other section; each section left out is named with its line numbers
  3. "parts 2 to 4" names part 3; "new-look 104 part 3" is another ticket's part and names none of this one's
  4. "3a" where the ticket has only Part 3 prints Part 3; with no part named, the parts are listed
  5. the second way tickets are written: "- **1a. Name.**" under Parts and "Part 1a:" over its boxes
  6. the other shapes real tickets have: Blocked by under a heading; a bold line inside a part stays that part's;
     "**Part 3, held: …**"; "1. **Name**" parts; a plain paragraph after the last part is for every part; "### Part" and a plain "Every part" over boxes; a part that has only
     boxes; a plain line over boxes that are two parts' ("Rule 1, parts 1 and 2", "**Parts 3 and 4**") or nobody's; later "Opened too" and
     dated lines; "parts 1 to 2" has 1b; "ticketing 24 part 2" is another ticket's; an indented Blocked by line
     that names the part prints with the entry it is under, and its neighbours don't; a capital in the part's name
  7. refused in one line with exit 2: a ticket with no parts, a part it doesn't have, a file that isn't there
  8. the ticket is never written
Ends 'errors: []'."""
import os, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(ROOT, 'tools', 'part.py')
errors = []

def want(cond, what):
    if not cond: errors.append(what)

ONE = '''# 07: The garden gate (brief 3)

Status: needs-triage

Type: task

Cut by a reader. A line nobody asked for.

**Screens:** `Gate`, `Latch`

**Drawings opened:** 1 Jan, by a reader.
- `Gate`: phone and desktop.
- `Latch`: phone.

**How to read this ticket:** as drawn.

**Blocked by:**
- Part 1 (the post): nothing.
- Part 2 (the hinge): part 1.
  - and the paint, bought already
- Part 3 (the latch): part 2; new-look 104 part 1.
- Part 4 (the bell): new-look 104 part 3.
- **One open pull request at a time in the shed:** parts 2 to 4.
- Staging must be free.

**The live app:** nothing changes.

## What is there today
A fence with a gap. Part 3 has a string.

## Parts

Each part is one pull request.

**Part 1: the post.** Dig.

**Part 2: the hinge.** Screw.
It takes two.

**Part 3: the latch.** Fit.

**Part 4: the bell.** Ring.

**Statements to name before the call:** none.

## What has to be true

**Every part**
- [ ] It is straight.

**Part 1: the post**
- [ ] The post stands.

**Part 2: the hinge**
- [ ] The hinge swings.

**Part 3: the latch**
- [ ] The latch holds.
- [ ] It opens from both sides.

**Part 4: the bell**
- [ ] The bell rings.

## For the builder
Bring gloves.

## Comments
None yet.
'''

TWO = '''# 08: The shed

Status: ready-for-agent

**Screens:** `Shed`

**Blocked by:**
- Part 1a (the floor): nothing.
- Part 1b (the walls): part 1a.

## Parts

Each is one pull request.

- **1a. The floor.** Lay it.
- **1b. The walls.** Raise them.

## What has to be true

Part 1a:
- [ ] The floor is level.

Part 1b:
- [ ] The walls are square.
'''

NONE = '''# 09: A small fix

Status: ready-for-agent

## What has to be true
- [ ] It is fixed.
'''

THREE = '''# 10: The pond

Status: needs-triage

**Screens:** `Pond`

**Drawings opened:** 1 Jan, by a reader.
- `Pond`: phone.

**2 Jan 2027, 09:00 to 09:05 NZDT,** by a reader: `Pond_desktop`.

**Opened too, 3 Jan,** the newer picture.
- `Pond-full`.

**How to read this ticket:** slowly.

## How it is cut

**Blocked by:**
- Part 1 (digging): nothing.
- Part 1b (the liner): part 1.
- Part 2 (water): two pull requests.
  - 2a (the hose): part 1b.
  - 2b (the pump): ticketing 24 part 3; new-look 104 parts 1a and 3.
- Part 3 (fish): part 2.
- Part 4 (a bench): nothing.
- Nobody stands in it: parts 1 to 2.

**The live app:** wetter.

## Parts

Dig first.

1. **Digging, the first half.** A spade.
   Migration: no.
1b. **The liner.** Black.
**Part 2: water.** Fill it.
**Held (the neighbour).** Not on Sundays.
**Part 3, held: fish.** Later.
### Part 4
A bench.

**The order:** as numbered.

If it rains, stop. This is for every part.

## What has to be true

Every part
- [ ] It holds water.

### Part 1
- [ ] The hole is dug.

Part 1b
- [ ] The liner is down.

Part 2: water
- [ ] It is full.
**Held (the neighbour).** None of these on a Sunday.
- [ ] The hose is coiled.

Rule 1, parts 1b and 2
- [ ] No link is under water.

Part 3 (held)
- [ ] Fish swim.

Part 5: the heron
- [ ] It is kept off.

**Parts 3 and 4**
- [ ] Nothing is built while it is held.

**A child by the water** (holds no part)
- [ ] Someone watches.

Before anyone swims (nobody's part; the owner ticks it)
- [ ] The water is tested.
'''

def run(*a):
    r = subprocess.run([sys.executable, TOOL, *a], capture_output=True, text=True, cwd=tempfile.gettempdir())
    return r.returncode, r.stdout, r.stderr

def in_order(out, lines, what):
    at = -1
    for l in lines:
        i = out.find(l + '\n', at + 1)
        want(i > at, f'{what}: missing or out of order: {l!r}')
        at = max(at, i)

with tempfile.TemporaryDirectory() as d:
    paths = {}
    for name, text in (('one', ONE), ('two', TWO), ('none', NONE), ('three', THREE)):
        paths[name] = os.path.join(d, name + '.md')
        open(paths[name], 'w', encoding='utf-8').write(text)

    # 1, 2, 3
    code, out, err = run(paths['one'], '3')
    want(code == 0 and not err, f'part 3: exit {code}, {err!r}')
    in_order(out, ['# 07: The garden gate (brief 3)', 'Status: needs-triage', '**Screens:** `Gate`, `Latch`',
                   '**Drawings opened:** 1 Jan, by a reader.', '- `Gate`: phone and desktop.', '- `Latch`: phone.',
                   '**Blocked by:**', '- Part 3 (the latch): part 2; new-look 104 part 1.',
                   '- **One open pull request at a time in the shed:** parts 2 to 4.', '- Staging must be free.',
                   '## Parts', 'Each part is one pull request.', '**Part 3: the latch.** Fit.',
                   '**Statements to name before the call:** none.', '## What has to be true', '**Every part**', '- [ ] It is straight.',
                   '**Part 3: the latch**', '- [ ] The latch holds.', '- [ ] It opens from both sides.', '## Not printed'], 'part 3')
    for gone in ('Part 1 (the post)', 'Part 2 (the hinge)', 'bought already', 'Part 4 (the bell)', 'Dig.', 'Screw.', 'It takes two.', 'Ring.',
                 'The post stands', 'The hinge swings', 'The bell rings', 'Bring gloves', 'None yet', 'A fence with a gap',
                 'Type: task', 'nobody asked for', 'How to read', 'The live app'):
        want(gone not in out, f'part 3 prints what is not its own: {gone!r}')
    for line in out.split('## Not printed')[0].split('\n'):
        want(not line or line in ONE.split('\n'), f'part 3: a line the ticket does not have: {line!r}')
    tail = out.split('## Not printed')[-1]
    for h, a, b in (('Above the first heading', 5, 26), ('What is there today', 29, 29), ('Parts', 35, 42),
                    ('What has to be true', 51, 62), ('For the builder', 65, 65), ('Comments', 68, 68)):
        want(f'- {h}: lines {a} to {b}, ' in tail, f'part 3: "{h}" is not named with lines {a} to {b}: {tail!r}')
    want(ONE.split('\n')[28] == 'A fence with a gap. Part 3 has a string.', 'the made-up ticket moved; fix the line numbers above')

    code, out, _ = run(paths['one'], '2')
    in_order(out, ['- Part 2 (the hinge): part 1.', '  - and the paint, bought already', '- Part 3 (the latch): part 2; new-look 104 part 1.', '- **One open pull request at a time in the shed:** parts 2 to 4.', '**Part 2: the hinge.** Screw.', 'It takes two.', '- [ ] The hinge swings.'], 'part 2')
    want('Part 1 (the post)' not in out and 'Part 4 (the bell)' not in out, 'part 2: an entry that names neither it nor no part')
    code, out, _ = run(paths['one'], '4')
    want('- Part 4 (the bell): new-look 104 part 3.' in out and 'Part 3 (the latch)' not in out, 'part 4: its own entry only')
    code, out, _ = run(paths['one'], '1')
    want('parts 2 to 4' not in out and '- Staging must be free.' in out and 'new-look 104' not in out, 'part 1: "parts 2 to 4" and another ticket\'s part 1 are not its own')

    # 4
    code, out, _ = run(paths['one'], '3a')
    want(code == 0 and '**Part 3: the latch.** Fit.' in out and 'The latch holds' in out, '3a does not print Part 3')
    code, out, _ = run(paths['one'])
    want((code, out) == (0, '1\n2\n3\n4\n'), f'the list of parts: {out!r}')

    # 5
    code, out, err = run(paths['two'], '1b')
    want(code == 0, f'the second form: exit {code}, {err!r}')
    in_order(out, ['# 08: The shed', 'Status: ready-for-agent', '**Screens:** `Shed`', '**Blocked by:**', '- Part 1b (the walls): part 1a.',
                   '## Parts', 'Each is one pull request.', '- **1b. The walls.** Raise them.', '## What has to be true', 'Part 1b:', '- [ ] The walls are square.'], 'the second form')
    want('Lay it' not in out and 'level' not in out and 'Part 1a (the floor)' not in out, 'the second form prints part 1a')
    want(run(paths['two'])[1] == '1a\n1b\n', 'the second form: the list of parts')

    # 6
    def got(part):
        code, out, err = run(paths['three'], part)
        want(code == 0 and not err, f'pond {part}: exit {code}, {err!r}')
        return out.split('## Not printed')[0]
    want(run(paths['three'])[1] == '1\n1b\n2\n3\n4\n5\n', f"pond: the list of parts: {run(paths['three'])[1]!r}")
    o = got('2')
    in_order(o + '\n', ['**Drawings opened:** 1 Jan, by a reader.', '- `Pond`: phone.', '**2 Jan 2027, 09:00 to 09:05 NZDT,** by a reader: `Pond_desktop`.',
                        '**Opened too, 3 Jan,** the newer picture.', '- `Pond-full`.', '**Blocked by:**', '- Part 2 (water): two pull requests.', '  - 2a (the hose): part 1b.',
                        '  - 2b (the pump): ticketing 24 part 3; new-look 104 parts 1a and 3.', '- Part 3 (fish): part 2.', '- Nobody stands in it: parts 1 to 2.',
                        '## Parts', 'Dig first.', '**Part 2: water.** Fill it.', '**Held (the neighbour).** Not on Sundays.', '**The order:** as numbered.', 'If it rains, stop. This is for every part.',
                        '## What has to be true', 'Every part', '- [ ] It holds water.', 'Part 2: water', '- [ ] It is full.',
                        '**Held (the neighbour).** None of these on a Sunday.', '- [ ] The hose is coiled.', 'Rule 1, parts 1b and 2', '- [ ] No link is under water.',
                        '**A child by the water** (holds no part)', '- [ ] Someone watches.', "Before anyone swims (nobody's part; the owner ticks it)", '- [ ] The water is tested.'], 'pond 2')
    for gone in ('Nothing is built while', 'How to read', 'Part 1 (digging)', 'Part 4 (a bench)', 'A spade', 'Black', 'Later', 'A bench', 'hole is dug', 'liner is down', 'Fish swim', 'kept off', 'wetter'):
        want(gone not in o, f'pond 2 prints what is not its own: {gone!r}')
    o = got('1B')
    in_order(o + '\n', ['- Part 1b (the liner): part 1.', '- Part 2 (water): two pull requests.', '  - 2a (the hose): part 1b.', '- Nobody stands in it: parts 1 to 2.',
                        '1b. **The liner.** Black.', 'Part 1b', '- [ ] The liner is down.', 'Rule 1, parts 1b and 2', '- [ ] No link is under water.', '- [ ] The water is tested.'], 'pond 1B')
    for gone in ('Part 1 (digging)', '2b (the pump)', 'Part 3 (fish)', 'A spade', 'Migration: no', 'Fill it', 'Not on Sundays', 'hole is dug', 'It is full', 'hose is coiled'):
        want(gone not in o, f'pond 1b prints what is not its own: {gone!r}')
    o = got('1')
    in_order(o + '\n', ['- Part 1 (digging): nothing.', '- Part 1b (the liner): part 1.', '- Nobody stands in it: parts 1 to 2.', '1. **Digging, the first half.** A spade.', '   Migration: no.', '### Part 1', '- [ ] The hole is dug.'], 'pond 1')
    want('2b (the pump)' not in o and 'Part 2 (water)' not in o and 'No link is under water' not in o, "pond 1: another ticket's part 1a, or parts 1b and 2's boxes, are not its own")
    o = got('3')
    in_order(o + '\n', ['- Part 3 (fish): part 2.', '**Part 3, held: fish.** Later.', 'Part 3 (held)', '- [ ] Fish swim.', '**Parts 3 and 4**', '- [ ] Nothing is built while it is held.', '- [ ] Someone watches.'], 'pond 3')
    want('2b (the pump)' not in o and 'Part 2 (water)' not in o and 'Fill it' not in o and 'Not on Sundays' not in o and 'A bench' not in o, 'pond 3: part 2 or 4, or another ticket\'s part 3, is not its own')
    o = got('4')
    in_order(o + '\n', ['- Part 4 (a bench): nothing.', '### Part 4', 'A bench.', 'If it rains, stop. This is for every part.', '**Parts 3 and 4**', '- [ ] Nothing is built while it is held.'], 'pond 4')
    want('Later' not in o and 'kept off' not in o, 'pond 4 prints part 3 or 5')
    o = got('5')
    in_order(o + '\n', ['## What has to be true', 'Every part', 'Part 5: the heron', '- [ ] It is kept off.', '- [ ] The water is tested.'], 'pond 5')
    want('Fish swim' not in o and 'No link is under water' not in o and 'Nothing is built while' not in o, 'pond 5 prints part 3, or the boxes for parts 1b and 2, or for 3 and 4')

    # 7
    for args, word in (((paths['none'], '1'), 'not cut into parts'), ((paths['none'],), 'not cut into parts'), ((paths['one'], '9'), 'no part 9'),
                       ((os.path.join(d, 'missing.md'), '1'), 'cannot be read'), ((), 'usage'), ((paths['one'], '1', '2'), 'usage')):
        code, out, err = run(*args)
        want(code == 2 and not out and err.count('\n') == 1 and word in err, f'{args[1:] or args}: wanted one line with "{word}" and exit 2, got {code}, {out!r}, {err!r}')

    # 8
    for name, text in (('one', ONE), ('two', TWO), ('none', NONE), ('three', THREE)):
        want(open(paths[name], encoding='utf-8').read() == text, f'{name}.md was written')

print('errors:', errors)
sys.exit(1 if errors else 0)
