"""Run with python3 deploy/hfmaps/test_deploy.py. No server access required."""
import copy
import runpy
import unittest
from pathlib import Path

tool = runpy.run_path(str(Path(__file__).with_name('mapwarper-deploy')))
overlay = tool['overlay']
verify_config = tool['verify_config']
WEB = 'ghcr.io/historyforge/mapwarper@sha256:' + 'a' * 64
DB = 'ghcr.io/historyforge/mapwarper-db@sha256:' + 'b' * 64
RENDERER = 'ghcr.io/historyforge/mapwarper-renderer@sha256:' + 'c' * 64


PINS = dict(web=WEB, renderer=RENDERER, db=DB)
LOCAL = 'mapwarper-web:rollback-' + 'd' * 64


class DeploymentChecks(unittest.TestCase):
    def test_pins_are_service_specific_and_immutable(self):
        for pins in ({}, {'web': WEB}, dict(PINS, proxy='caddy')):
            with self.assertRaises(SystemExit):
                overlay(pins)
        self.assertEqual(overlay(PINS), f'services:\n  db:\n    image: {DB}\n'
                         f'  renderer:\n    image: {RENDERER}\n  web:\n    image: {WEB}\n')
        self.assertIn(f'image: {LOCAL}\n', overlay(dict(PINS, web=LOCAL)))
        for invalid in (DB, RENDERER, 'ghcr.io/historyforge/mapwarper:latest', WEB[:-1],
                        LOCAL.replace('web', 'db'), 'mapwarper-web:latest'):
            with self.assertRaises(SystemExit):
                overlay(dict(PINS, web=invalid))

    def test_only_selected_image_may_change(self):
        current = {'services': {'web': {'image': LOCAL, 'volumes': ['maps']},
                                'db': {'image': DB}, 'renderer': {'image': RENDERER}}}
        proposed = copy.deepcopy(current)
        proposed['services']['web'] = {'image': WEB, 'volumes': ['maps']}
        verify_config(copy.deepcopy(current), copy.deepcopy(proposed), 'web', WEB)
        verify_config(copy.deepcopy(proposed), copy.deepcopy(current), 'web', LOCAL)
        for service, change in [('web', {'build': {}}), ('web', {'volumes': []}),
                                ('db', {'image': DB[:-1] + 'd'}), ('renderer', {'restart': 'no'})]:
            broken = copy.deepcopy(proposed)
            broken['services'][service].update(change)
            with self.assertRaises(SystemExit):
                verify_config(copy.deepcopy(current), broken, 'web', WEB)


if __name__ == '__main__':
    unittest.main()
