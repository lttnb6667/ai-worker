import abilityTest from './Ability.test';
import dbSmokeTest from './DbSmoke.test';

export default function testsuite() {
  abilityTest();
  dbSmokeTest();
}
