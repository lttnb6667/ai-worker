import validatorTest from './Validator.test';
import localUnitTest from './LocalUnit.test';
import llmServiceTest from './LlmService.test';
import scheduleAlgoTest from './ScheduleAlgo.test';
import migrationTest from './Migration.test';
import goldenSetTest from './GoldenSet.test';
import providerPresetsTest from './ProviderPresets.test';
import notifierTest from './Notifier.test';

export default function testsuite() {
  validatorTest();
  localUnitTest();
  llmServiceTest();
  scheduleAlgoTest();
  migrationTest();
  goldenSetTest();
  providerPresetsTest();
  notifierTest();
}
