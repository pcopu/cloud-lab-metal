// Offline lowering for the pinned numeric recipe language. There is no JS runtime
// in the resulting Swift package. Do not silently accept new syntax or APIs.
import { parse } from 'acorn';
import { strict as assert } from 'node:assert';
export const ast = code => parse(code, { sourceType:'module', ecmaVersion:2022 }).body
  .map(node => node.type === 'ExportNamedDeclaration' ? node.declaration : node).filter(Boolean);
const quote = JSON.stringify;
const number = n => Number.isInteger(n) ? n + '.0' : String(n);
const list = (a, fn) => a.map(fn).join(', ');
const id = n => '_' + n.name;
const indent = str => str.split('\n').map(line => '    ' + line).join('\n');
const fail = n => { throw Error('Unexpected source construct at ' + n.start + ': ' + n.type); };
export function literal(x) {
  if (typeof x === 'string') return quote(x);
  if (typeof x === 'number') return number(x);
  if (Array.isArray(x) && x.length === 3) return 'Vector(' + list(x,number) + ')';
  throw Error('Not a scalar or vector: ' + x);
}
function expression(n) {
  switch(n.type) {
    case 'Identifier': return id(n);
    case 'Literal': return literal(n.value);
    case 'UnaryExpression':
      if (n.operator !== '-') fail(n);
      return '(-' + expression(n.argument) + ')';
    case 'BinaryExpression': {
      const l=expression(n.left), r=expression(n.right);
      if (n.operator === '**') return 'pow(' + l + ', ' + r + ')';
      if (n.operator === '&') return 'Double(Int(' + l + ') & Int(' + r + '))';
      if (!['+','-','*','/','>','<','<=','>='].includes(n.operator)) fail(n);
      return '(' + l + ' ' + n.operator + ' ' + r + ')';
    }
    case 'MemberExpression':
      if (n.object.name === 'Math' && n.property.name === 'PI') return 'Double.pi';
      return fail(n);
    case 'CallExpression': {
      const f=n.callee;
      let name;
      if (f.type === 'Identifier') name = id(f);
      else if (f.object?.name === 'Math' && ['sin','cos','max','sqrt','floor','hypot'].includes(f.property.name))
        name = f.property.name;
      else fail(n);
      return name + '(' + list(n.arguments,expression) + ')';
    }
    default: return fail(n);
  }
}
function group(body) { return body.map(statement).join('\n'); }
function block(n) {
  return '{\n' + indent(n.type === 'BlockStatement' ? group(n.body) : statement(n)) + '\n}';
}
function statement(n) {
  switch(n.type) {
    case 'ExpressionStatement': return expression(n.expression);
    case 'IfStatement':
      if (n.alternate) fail(n);
      return 'if ' + expression(n.test) + ' ' + block(n.consequent);
    case 'ContinueStatement': return 'continue';
    case 'VariableDeclaration':
      if (n.kind !== 'const') fail(n);
      return n.declarations.map(d => 'let ' + id(d.id) + ' = ' + expression(d.init)).join('\n');
    case 'ForStatement': {
      const [{id: variable, init}] = n.init.declarations;
      assert.equal(n.test.left.name,variable.name);
      assert.equal(n.update.argument.name,variable.name);
      if (n.update.operator !== '++' || !['<','<='].includes(n.test.operator)) fail(n);
      const bound = n.test.operator === '<' ? 'to' : 'through';
      const body = block(n.body);
      const binding = new RegExp('\\b' + id(variable) + '\\b').test(body) ? id(variable) : '_';
      return 'for ' + binding + ' in stride(from: ' + expression(init) + ', ' + bound +
        ': ' + expression(n.test.right) + ', by: 1.0) ' + body;
    }
    case 'ForOfStatement': {
      const names = n.left.declarations[0].id.elements;
      const tuple = '(' + list(names,id) + ')';
      const type = '(' + list(names,()=>'Double') + ')';
      const rows = n.right.elements.map(row => {
        assert.equal(row.elements.length,names.length);
        return '(' + list(row.elements,expression) + ')';
      });
      return 'let rows: [' + type + '] = [\n' + indent(rows.join(',\n')) + '\n]\nfor ' +
        tuple + ' in rows ' + block(n.body);
    }
    case 'FunctionDeclaration':
      return 'func ' + id(n.id) + '(' + list(n.params,p=>'_ '+id(p)+': Double') + ') ' + block(n.body);
    default: return fail(n);
  }
}

export function recipes(code, families) {
  const functions = ast(code).filter(n => n.type === 'FunctionDeclaration' && families.includes(n.id.name));
  assert.deepEqual(functions.map(n=>n.id.name),families);
  const implementations = functions.map(f => 'private func ' + id(f.id) + '() ' + block(f.body));
  const dispatch = functions.map(f => 'case ' + quote(f.id.name) + ': ' + id(f.id) + '()');
  dispatch.push('default: preconditionFailure("Unknown cloud family")');
  return ['import Foundation', 'extension Scaffold {', indent('func emit(_ family: String) {\n' +
    indent('switch family {\n' + dispatch.join('\n') + '\n}') + '\n}'),
    ...implementations.map(indent), '}'].join('\n') + '\n';
}

export function catalog({clouds, lighting, defaults}, revision) {
  const types = { cloud:'String', lighting:'String', seed:'UInt32', pass:'Int' };
  const emitTable = (object,type) => Object.entries(object).map(([key,row]) => {
    const args = Object.entries(row).map(([k,v]) => k+': '+(k==='kind' ? String(v) : literal(v)));
    return '    ' + quote(key) + ': ' + type + '(' + args.join(', ') + ')';
  }).join(',\n');
  const fields = [...Object.keys(defaults), 'bearing', 'elevation', 'pace'];
  const params = fields.map(k => {
    const t = k === 'seed' ? 'Double' : (types[k] || 'Double');
    if (k === 'bearing' || k === 'elevation' || k === 'pace') return k + ': Double? = nil';
    return k + ': ' + t + ' = ' + (k === 'pass' ? defaults[k] : literal(defaults[k]));
  });
  const input = params.join(',\n    ');
  const assignments = fields.map(k => {
    if (k === 'cloud') return 'self.cloud = clouds[cloud] == nil ? ' + quote(defaults.cloud) + ' : cloud';
    if (k === 'lighting') return 'self.lighting = lamps[lighting] == nil ? ' + quote(defaults.lighting) + ' : lighting';
    if (k === 'bearing' || k === 'elevation') return 'self.' + k + ' = ' + k + ' ?? lamps[self.lighting]!.' + k;
    if (k === 'seed') return 'self.seed = wrappedSeed(seed)';
    return 'self.' + k + ' = ' + k;
  });
  return ['public let sourceRevision = ' + quote(revision),
    'public let clouds: [String: Cloud] = [',emitTable(clouds,'Cloud'),']',
    'let lamps: [String: Light] = [',emitTable(lighting,'Light'),']',
    'public let lighting = lamps', 'public struct Scene: Codable, Equatable {',
    indent(fields.map(k=>'public var '+k+': '+(k==='pace' ? 'Double?' : types[k] || 'Double')).join('\n')),
    indent('public init(\n    ' + input + '\n) {\n' + indent(assignments.join('\n')) + '\n}'), '}',
    'public func scene(\n    ' + input + '\n) -> Scene {',
    indent('Scene(' + list(fields,k=>k+': '+k) + ')'), '}', 'public let defaults = Scene()'].join('\n') + '\n';
}

export function routes(camera, motion, source, families) {
  const def = ast(source).find(n => n.id?.name === 'flight');
  const declarations = def.body.body.flatMap(n => n.declarations || []);
  const count = declarations.find(n => n.id.name === 'keys').init.elements.length;
  assert(count >= 4);
  const data = ['import CloudLabMetal', 'public let duration = ' + number(camera.duration),
    'let knots: [String: [[Double]]] = ['];
  for (const family of families) {
    const keyframes = Array.from({length: count}, (_,i) => {
      const v = camera.flight(family,i * camera.duration / count,16 / 9);
      return '[' + list([...v.position,v.yaw,v.pitch,v.fov],number) + ']';
    });
    data.push('    ' + quote(family) + ': [\n' + indent(indent(keyframes.join(',\n'))) + '\n    ],');
  }
  data.push(']', 'public let experiences: [String: Experience] = [');
  for (const [key, source] of Object.entries(motion.experiences)) {
    const {name,pan,lead,phase} = source;
    const args = Object.entries(motion.recipe(key)).map(([k,v]) => k + ': ' + (k === 'pass' ? v : literal(v)));
    data.push('    '+quote(key)+': Experience(name: '+quote(name)+', pan: '+(pan ?? 'nil')+
      ', lead: '+(lead ?? 0)+', phase: '+(phase ?? 0)+', state: Scene('+args.join(', ')+')),');
  }
  data.push(']');
  return data.join('\n') + '\n';
}
