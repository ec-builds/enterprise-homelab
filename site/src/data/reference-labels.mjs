// Display names for reference category folders, where capitalizing the folder name isn't enough.
// Shared by the sidebar (astro.config.mjs) and the home page.
export const REFERENCE_LABELS = { adguard: 'AdGuard', nut: 'NUT', rustdesk: 'RustDesk', ssh: 'SSH', urbackup: 'UrBackup', wireguard: 'WireGuard' };

export const referenceLabel = (dir) => REFERENCE_LABELS[dir] ?? dir.charAt(0).toUpperCase() + dir.slice(1);
