// afterPack hook for electron-builder
// Removes the SUID chrome-sandbox binary that causes AppImage launch failures.
const fs = require('fs');
const path = require('path');

exports.default = async function afterPack(context) {
  const appOutDir = context.appOutDir;

  // ── Step 1: Remove chrome-sandbox (it needs SUID root, useless in AppImage) ──
  const chromeSandbox = path.join(appOutDir, 'chrome-sandbox');
  if (fs.existsSync(chromeSandbox)) {
    console.log('[afterPack] Removing chrome-sandbox for AppImage compatibility');
    fs.unlinkSync(chromeSandbox);
  }

};
