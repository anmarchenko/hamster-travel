// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import 'phoenix_html';

// Establish Phoenix Socket and LiveView configuration.
import { Socket } from 'phoenix';
import { LiveSocket } from 'phoenix_live_view';
import initLiveStash from '../../deps/live_stash/assets/js/live-stash.js';
import topbar from '../vendor/topbar';

// alpinejs for interactivity and persist plugin for local storage
import Alpine from 'alpinejs';
import persist from '@alpinejs/persist';
import collapse from '@alpinejs/collapse';

// live_select UI component
import live_select from 'live_select';
import PetalComponents from '../../deps/petal_components/assets/js/petal_components';

// hamster travel components
import DayRangeSelect from './day_range_select';
import DateRangePicker from './date_range_picker';
import MoneyInput from './money_input';
import LocationInput from './location_input';
import PlaceDetails from './place_details';
import TransferDragDrop from './transfer_drag_drop';
import ActivityDragDrop from './activity_drag_drop';
import AtlasShelves from './atlas_shelves';
import AtlasReader from './atlas_reader';
import DiscoveryMap from './discovery_map';
import PackingDragDrop from './packing_drag_drop';
import PhotoGallery from './photo_gallery';
import { lazyHook } from './lazy_hook';
import { registerPdfDownloadHandler } from './pdf_download';
import { initTheme } from './theme';
import { initOfflineNotes, updateOfflineNoteTemplate } from './offline_notes';
import {
  connectionSocketOptions,
  createConnectionController,
} from './connection_controller';
import {
  initOfflineReadOnly,
  lockAddedOfflineRegion,
  OfflineReadOnly,
  preserveOfflineLock,
} from './offline_read_only';

Alpine.plugin(persist);
Alpine.plugin(collapse);
window.Alpine = Alpine;

initTheme();
Alpine.start();

let csrfToken = document
  .querySelector("meta[name='csrf-token']")
  .getAttribute('content');

let hooks = {
  ...PetalComponents,
  ...live_select,
  ...DayRangeSelect,
  ...DateRangePicker,
  ...MoneyInput,
  ...LocationInput,
  ...PlaceDetails,
  ...TransferDragDrop,
  ...ActivityDragDrop,
  AtlasShelves,
  AtlasReader,
  JournalReader: AtlasReader,
  DiscoveryMap,
  ...PackingDragDrop,
  ...PhotoGallery,
  BudgetExpenseSheet: lazyHook(() => import('./budget_expense_sheet'), 'BudgetExpenseSheet'),
  FinancialReport: lazyHook(() => import('./financial_report'), 'FinancialReport'),
  ProfileHistory: lazyHook(() => import('./profile_history'), 'ProfileHistory'),
  FormattedTextArea: lazyHook(() => import('./formatted_text_area'), 'FormattedTextArea'),
  ActivityMap: lazyHook(() => import('./activity_map'), 'ActivityMap'),
  UserMap: lazyHook(() => import('./user_map'), 'UserMap'),
  OfflineReadOnly,
};

let liveSocket = new LiveSocket('/live', Socket, {
  ...connectionSocketOptions,
  params: initLiveStash({ _csrf_token: csrfToken }),
  hooks: hooks,
  dom: {
    onBeforeElUpdated(from, to) {
      if (from._x_dataStack) {
        window.Alpine.clone(from, to);
      }

      preserveOfflineLock(from, to);
      updateOfflineNoteTemplate(from, to);
    },
    onNodeAdded: lockAddedOfflineRegion,
  },
});

initOfflineNotes();
initOfflineReadOnly();

// Show progress bar on live navigation and form submits after 200ms of waiting
topbar.config({ barColors: { 0: '#29d' }, shadowColor: 'rgba(0, 0, 0, .3)' });

let topBarScheduled = undefined;
window.addEventListener('phx:page-loading-start', () => {
  if (!topBarScheduled) {
    topBarScheduled = setTimeout(() => topbar.show(), 200);
  }
});

function stopPageLoading() {
  clearTimeout(topBarScheduled);
  topBarScheduled = undefined;
  topbar.hide();
}

window.addEventListener('phx:page-loading-stop', stopPageLoading);
window.addEventListener('hamster:connection-state', ({ detail }) => {
  if (detail.state === 'failed') {
    stopPageLoading();
  }
});

registerPdfDownloadHandler();

// connect if there are any LiveViews on the page
const connectionController = createConnectionController(liveSocket);
connectionController.connect();

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket;
