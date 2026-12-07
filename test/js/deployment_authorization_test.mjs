import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

test('agents may only start the fixed deployment service', () => {
  let authorize;
  vm.runInNewContext(
    readFileSync(new URL('../../deployment/polkit/hamster-travel-deploy.rules', import.meta.url), 'utf8'),
    { polkit: { addRule: rule => { authorize = rule; }, Result: { YES: 'yes' } } },
  );
  const request = (user = 'marvin', unit = 'hamster-travel-deploy.service', verb = 'start',
    id = 'org.freedesktop.systemd1.manage-units') => authorize(
    { id, lookup: key => ({ unit, verb })[key] }, { user },
  );
  assert.equal(request(), 'yes');
  assert.equal(request('someone-else'), undefined);
  assert.equal(request('marvin', 'sshd.service'), undefined);
  for (const verb of ['stop', 'restart', 'kill', 'set-property', undefined]) {
    assert.equal(request('marvin', 'hamster-travel-deploy.service', verb === undefined ? null : verb), undefined);
  }
  assert.equal(request('marvin', 'hamster-travel-deploy.service', 'start', 'org.freedesktop.systemd1.manage-unit-files'), undefined);
});
