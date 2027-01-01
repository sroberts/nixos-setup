# Input-rev table between two flake.lock files: one line per locked node
# whose rev (or narHash, for inputs without a rev) changed.
def short: if . == null then "-" else .[0:7] end;
def day: if . == null then "?" else todate[0:10] end;
$old[0].nodes as $o
| .nodes
| to_entries[]
| select(.value.locked != null)
| .key as $k
| .value.locked as $n
| ($o[$k].locked // {}) as $p
| select(($p.rev // $p.narHash) != ($n.rev // $n.narHash))
| "\($k)  \($p.rev | short) (\($p.lastModified | day)) -> \($n.rev | short) (\($n.lastModified | day))"
