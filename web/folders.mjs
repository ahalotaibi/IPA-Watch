// Group My Apps entries into the same categories used by the Add page.
// Every app is placed in at most one section; anything left over goes last.
export function groupFolderApps(items, groups, nameOf = item => item.name ?? '', fallbackTitle = 'My Apps') {
  const remaining = new Set(items);
  const sections = [];
  for (const [title, names] of groups) {
    const entries = items.filter(item => remaining.has(item) &&
      names.some(name => name.toLowerCase() === String(nameOf(item) ?? '').toLowerCase()));
    if (!entries.length) continue;
    for (const item of entries) remaining.delete(item);
    sections.push([title, entries]);
  }
  const rest = items.filter(item => remaining.has(item));
  if (rest.length) sections.push([fallbackTitle, rest]);
  return sections;
}

// Apply an add/edit/rename to the folder list. Selecting an app always removes it
// from every other folder first, so the same app can only live in one place.
export function applyFolderEdit(folders, folder, { name, appKeys = [], renameOnly = false } = {}) {
  const isNew = !folders.some(existing => existing.id === folder.id);
  if (renameOnly) {
    return folders.map(existing => existing.id === folder.id ? { ...existing, name } : existing);
  }
  const keys = [...appKeys];
  const updated = folders.map(existing => existing.id === folder.id
    ? { ...existing, name, appKeys: keys }
    : { ...existing, appKeys: existing.appKeys.filter(key => !keys.includes(key)) });
  if (isNew) updated.push({ ...folder, name, appKeys: keys });
  return updated;
}

// Deleting a folder only drops the folder entry; its apps stay tracked in My Apps.
export function removeFolder(folders, folderID) {
  return folders.filter(folder => folder.id !== folderID);
}

// Forget folder members that are no longer tracked without touching the tracked list.
export function pruneFolderApps(folders, trackedKeys) {
  const tracked = new Set(trackedKeys);
  return folders.map(folder => ({ ...folder, appKeys: folder.appKeys.filter(key => tracked.has(key)) }));
}
