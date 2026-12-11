"""Noclip ends when the NoClip permission is lost mid-flight.

vMenu's noclip key needs the NoClip permission to switch noclip off as well as on, so a player whose
permission was removed while flying (a role refresh, or PSRP War Overseer Mode ending) used to be stuck
invisible with no collision. Source checks: SetPermissions switches noclip off through NoClip.ForceOff,
which skips the canDoInteraction gate, while switching on still goes through it.

Run from the repository root: python tests/noclip-permission-loss/test_noclip_permission_loss.py
"""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
read = lambda rel: (root / rel).read_text(encoding='utf-8-sig')
noclip = read('vMenu/Noclip.cs')
main_menu = read('vMenu/MainMenu.cs')


def member(source, pattern):
    found = re.search(pattern, source, re.M | re.S)
    assert found, f'missing: {pattern}'
    return found[0]


set_active = member(noclip, r'^        internal static void SetNoclipActive\(bool active\).*?^        }$')
assert 'CanDoInteraction("noclip")' in set_active, 'the toggle still asks canDoInteraction'
assert set_active.index('CanDoInteraction("noclip")') < set_active.index('ApplyNoclipActive(active)'), \
    'the toggle asks before it changes anything'

force_off = member(noclip, r'^        internal static bool ForceOff\(\).*?^        }$')
assert 'CanDoInteraction' not in force_off and 'IsAllowed' not in force_off, 'ForceOff needs no gate or permission'
assert force_off.index('if (!NoclipActive)') < force_off.index('ApplyNoclipActive(false)'), \
    'ForceOff does nothing when noclip is already off'
assert 'return true;' in force_off and 'return false;' in force_off, 'ForceOff reports whether it switched noclip off'

apply = member(noclip, r'^        private static void ApplyNoclipActive\(bool active\).*?^        }$')
for needed in ('NoclipActive = active;', 'Set("vmenu_noclip_active", NoclipActive, true)',
               'TriggerEvent("vMenu:Integrations:Action", "noclip", actionData)'):
    assert needed in apply, f'ApplyNoclipActive keeps: {needed}'
print('PASS: ForceOff switches noclip off without the gate; the toggle is still gated')

set_permissions = member(main_menu, r'^        public static async void SetPermissions\(string permissionsList\).*?^        }$')
stored = set_permissions.index('vMenuShared.PermissionsManager.SetPermissions(permissionsList);')
check = set_permissions.index('if (!IsAllowed(Permission.NoClip) && NoClip.ForceOff())')
assert stored < check, 'the check uses the permissions just received'
assert 'Notify.Info(' in set_permissions[check:check + 300], 'the player is told why noclip ended'
print('PASS: losing NoClip while flying turns noclip off when the permissions arrive')

print('All noclip permission loss checks passed')
