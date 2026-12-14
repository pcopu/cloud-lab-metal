// Opt-in only. Do not alter the published historical adapters.
export function reuse(read, once) {
  once('    public static func noise() throws -> Data { try data("cells.dat") }',[
    '    public static func noise() throws -> Data {',
    '        #if REUSE_PINNED_NOISE',
    '        let directory = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent()',
    '        return try SharedCells.checked(in:directory)',
    '        #else',
    '        return try data("cells.dat")',
    '        #endif',
    '    }'
  ].join('\n'));
  return '\n' + read('Demo/Benchmark/SharedCells.swift');
}

export function sharedAssembly(input) {
  let s = input;
  function once(before,after) {
    if (s.split(before).length !== 2) throw Error('Assembler changed.');
    s = s.replace(before,()=>after);
  }
  const declaration='cache="$2"';
  once(declaration,[declaration,
    'if [[ "$#" != 2 && ( "$#" != 3 || "$3" != --share-noise ) ]]; then exit 2; fi',
    'mode=COPY_PINNED_NOISE',
    'if [[ "$#" == 3 ]]; then',
    '  [[ "$fixture" =~ ^\\.\\./([A-Za-z0-9_-]{1,64})$ ]]',
    '  leaf="${BASH_REMATCH[1]}"',
    '  [[ "$PWD" == "$(pwd -P)" && "$(basename "$PWD")" != "$leaf" ]]',
    '  [[ ! -L "$fixture" && -d "$fixture" && ! -L "$fixture/Resources" && -d "$fixture/Resources" ]]',
    '  for input in main.swift reference.html Resources/cells.dat Resources/CloudLab.metal.txt; do',
    '    [[ ! -L "$fixture/$input" && -f "$fixture/$input" ]]',
    '  done',
    '  mode=REUSE_PINNED_NOISE',
    'fi'
  ].join('\n'));
  once('cp "$fixture/Resources/cells.dat" "$fixture/Resources/CloudLab.metal.txt" Resources/',[
    'if [[ "$mode" == REUSE_PINNED_NOISE ]]; then',
    '  [[ ! -e BenchmarkFixture.txt && ! -L BenchmarkFixture.txt ]]',
    '  printf "%s" "$leaf" > BenchmarkFixture.txt',
    'else',
    '  cp "$fixture/Resources/cells.dat" Resources/',
    'fi',
    'cp "$fixture/Resources/CloudLab.metal.txt" Resources/'
  ].join('\n'));
  once('swiftc -parse-as-library','swiftc -D "$mode" -parse-as-library');
  return s;
}
