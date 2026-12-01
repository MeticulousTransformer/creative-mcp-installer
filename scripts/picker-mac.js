// One checkbox window for the macOS launcher (JavaScript for Automation, no extra installs).
// Usage: osascript -l JavaScript picker-mac.js <found-ai-apps, e.g. "codex,claude-code">
// Prints "install <creative,list> <ai,list>", "preview <creative,list> <ai,list>" or "cancel".
ObjC.import('Cocoa');

const CREATIVE = [
  ['after-effects', 'After Effects'],
  ['premiere-pro', 'Premiere Pro'],
  ['blender', 'Blender'],
  ['godot', 'Godot'],
  ['unreal-engine', 'Unreal Engine'],
];
const AI = [
  ['codex', 'Codex'],
  ['claude-code', 'Claude Code'],
  ['claude-desktop', 'Claude desktop'],
  ['gemini', 'Gemini CLI'],
];
const CREATIVE_DEFAULTS = ['after-effects', 'premiere-pro'];

function run(argv) {
  const found = (argv[0] || '').split(',').filter(Boolean);
  const app = $.NSApplication.sharedApplication;
  app.setActivationPolicy($.NSApplicationActivationPolicyRegular);
  app.activateIgnoringOtherApps(true);

  const rowHeight = 26;
  const width = 440;
  const height = 34 + rowHeight * CREATIVE.length;
  const view = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, width, height));

  // Columns: creative apps on the left, AI apps on the right. Origin is bottom-left.
  function column(x, heading, items, isTicked, note) {
    const label = $.NSTextField.labelWithString(heading);
    label.font = $.NSFont.boldSystemFontOfSize(13);
    label.frame = $.NSMakeRect(x, height - 20, 210, 18);
    view.addSubview(label);
    return items.map(([id, name], index) => {
      const box = $.NSButton.checkboxWithTitleTargetAction(name + note(id), $(), $());
      box.frame = $.NSMakeRect(x, height - 30 - rowHeight * (index + 1), 210, 22);
      box.state = isTicked(id) ? $.NSControlStateValueOn : $.NSControlStateValueOff;
      view.addSubview(box);
      return [id, box];
    });
  }
  const creative = column(0, 'Creative apps', CREATIVE, id => CREATIVE_DEFAULTS.includes(id), () => '');
  const ai = column(230, 'AI apps to connect them to', AI,
    id => found.includes(id), id => (found.includes(id) ? '' : '  (not found)'));

  const ticked = boxes => boxes.filter(([, box]) => box.state === $.NSControlStateValueOn).map(([id]) => id).join(',');
  // Tests: draw the checkboxes to a PNG and return the defaults without opening a window.
  const snapshot = $.NSProcessInfo.processInfo.environment.objectForKey('CREATIVE_PICKER_SNAPSHOT');
  if (!snapshot.isNil()) {
    const image = view.bitmapImageRepForCachingDisplayInRect(view.bounds);
    view.cacheDisplayInRectToBitmapImageRep(view.bounds, image);
    image.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $()).writeToFileAtomically(snapshot, true);
    return ['install', ticked(creative), ticked(ai)].join(' ');
  }
  let message = 'Tick what to set up, then click Install. Preview shows the steps without changing anything.';
  for (;;) {
    const alert = $.NSAlert.alloc.init;
    alert.messageText = 'Creative MCP Installer';
    alert.informativeText = message;
    alert.accessoryView = view;
    alert.addButtonWithTitle('Install');   // 1000
    alert.addButtonWithTitle('Preview');   // 1001
    alert.addButtonWithTitle('Cancel');    // 1002
    alert.window.initialFirstResponder = creative[0][1];
    const button = alert.runModal;
    if (button !== 1000 && button !== 1001) return 'cancel';
    const picked = [ticked(creative), ticked(ai)];
    if (picked[0] && picked[1]) return [button === 1000 ? 'install' : 'preview', ...picked].join(' ');
    message = 'Tick at least one creative app and at least one AI app.';
  }
}
