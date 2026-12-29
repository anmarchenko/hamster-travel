/**
 * Hamster Travel MCP tool inputs and decoded outputs.
 * Runtime length, range and array-size limits are defined in mcp-tools.json.
 * Optional input fields are omitted. Location fields accept null to clear; unknown input keys are rejected.
 */
export type UUID = string;
export type ItemId = number; // Positive application ID.
export type CityId = number; // Positive application ID returned by search_cities.
export type Revision = string; // Opaque revision from a read or successful write.
export type RequestId = string; // Nonempty; up to 80 characters.
export type ISODate = string; // YYYY-MM-DD.
export type TransferTime = string; // Local HH:MM at the endpoint, matching the web form.
export type Markdown = string;
export type Currency = string;
export type DecimalAmount = string; // Decimal major currency units.
export type DayIndex = number; // Integer, 0..29 and within the trip.
export type DayCount = number; // Integer, 1..30.
export type Position = number; // Integer, 0..100.
export type Rank = number; // Opaque read-only ordering value.
export type TripStatus = "draft" | "planned" | "finished";
export type SearchStatus = TripStatus | "all";
export type Priority = 1 | 2 | 3;
export type TransportMode = "flight" | "train" | "bus" | "car" | "taxi" | "boat";
export type Detail = "summary" | "full";
export type Scope = "travel:read" | "travel:write";
export type ItemType =
  | "destination" | "accommodation" | "transfer" | "activity"
  | "note" | "day_expense" | "expense";
export type Section =
  | "destinations" | "accommodations" | "transfers" | "activities"
  | "notes" | "day_expenses" | "expenses" | "photos";
export type JsonValue = null | boolean | number | string | JsonValue[] | JsonObject;
export interface JsonObject { [key: string]: JsonValue }

export interface DateRange {
  start_date: ISODate;
  end_date: ISODate;
}
export type Schedule =
  | (DateRange & { duration?: never })
  | { duration: DayCount; start_date?: never; end_date?: never };
/** Creation defaults to one day; updates preserve the existing schedule. */
export interface OmittedSchedule {
  start_date?: never;
  end_date?: never;
  duration?: never;
}
export interface TripMetadata {
  name?: string; // Up to 200 characters.
  status?: TripStatus;
  currency?: Currency;
  people_count?: number; // Integer, 1..100.
}
/** Creates a public trip. Defaults: draft, EUR, two people. */
export type TripCreate = TripMetadata & { name: string } & (Schedule | OmittedSchedule);
/** Existing trip visibility is preserved. */
export type TripPatch = TripMetadata & (Schedule | OmittedSchedule);
export type TripSummary = {
  id: UUID;
  name: string;
  slug: string;
  status: TripStatus;
  duration: DayCount; // Also derived and returned for dated trips.
  currency: Currency;
  people_count: number;
} & (DateRange | { start_date?: never; end_date?: never });

export interface CostInput {
  amount: DecimalAmount; // Nonnegative; up to 12 integer and 4 fractional digits.
  currency?: Currency; // Existing expense currency or the trip currency by default.
}
export interface Money {
  amount: DecimalAmount;
  currency: Currency;
}
export interface DestinationData {
  city_id: CityId;
  start_day: DayIndex;
  end_day: DayIndex; // Inclusive.
}
export interface AccommodationData {
  name: string;
  start_day: DayIndex; // Check-in day.
  end_day: DayCount; // Exclusive checkout day; 0 to 2 means two nights.
  link?: string;
  address?: string;
  location?: LocationInput; // Supply address or location in each item.
  note?: Markdown;
  cost?: CostInput;
}
export interface TransferData {
  transport_mode: TransportMode;
  departure_city_id: CityId;
  arrival_city_id: CityId;
  day_index: DayIndex;
  departure_time: TransferTime;
  arrival_time: TransferTime;
  departure_station?: string;
  arrival_station?: string;
  departure_location?: EndpointLocationInput;
  arrival_location?: EndpointLocationInput;
  vessel_number?: string;
  carrier?: string;
  note?: Markdown;
  cost?: CostInput;
}
/** A named place visited: museum, sight, park or restaurant. */
export interface ActivityData {
  name: string;
  day_index: DayIndex;
  priority?: Priority; // Default: 2.
  link?: string;
  address?: string;
  location?: LocationInput; // Supply address or location in each item.
  description?: Markdown;
  position?: Position;
  cost?: CostInput;
}
export interface NoteData {
  title: string;
  text?: Markdown;
  position?: Position;
}
export interface DayExpenseData {
  name: string;
  day_index: DayIndex;
  link?: string;
  position?: Position;
  cost?: CostInput;
}
export interface ExpenseData {
  cost: CostInput;
  name?: string;
}
export interface ItemDataByType {
  destination: DestinationData;
  accommodation: AccommodationData;
  transfer: TransferData;
  activity: ActivityData;
  note: NoteData;
  day_expense: DayExpenseData;
  expense: ExpenseData;
}
export type CreateItem = {
  [K in ItemType]: { type: K; data: ItemDataByType[K]; ref?: string }
}[ItemType];
export interface ProseFieldsByType {
  destination: never;
  accommodation: "note";
  transfer: "note";
  activity: "description";
  note: "text";
  day_expense: never;
  expense: never;
}
export interface TextEdit<F extends string = "text" | "description" | "note"> {
  field: F;
  find: Markdown; // Empty appends; otherwise exactly one match is required.
  replace: Markdown;
}
/** Use text_edits for existing nonempty prose and omit that field from data. */
export type ExistingItem = {
  [K in ItemType]: {
    type: K;
    id: ItemId;
    data: Partial<ItemDataByType[K]>;
    ref?: string;
  } & ([ProseFieldsByType[K]] extends [never]
    ? { text_edits?: never }
    : { text_edits?: TextEdit<ProseFieldsByType[K]>[] })
}[ItemType];
export type UpdateItem = CreateItem | ExistingItem;
export interface DeleteItem {
  type: ItemType;
  id: ItemId;
  delete_cost?: boolean; // Required as true when deleting a linked expense too.
}

/** Coordinates are strongly preferred for hotels, activities and transfer endpoints, from search or direct entry. */
/** Input snapshots replace the saved location; omitted fields preserve the whole association. */
export interface PointInput {
  lat: number; // -90..90; paired with lon.
  lon: number; // -180..180; paired with lat.
}
export type EndpointLocationInput = PointInput | null;
export type LocationInput =
  | (PointInput & { address?: string })
  | { address: string; lat?: never; lon?: never }
  | null;
export interface LocationFields {
  address?: string;
  lat?: number;
  lon?: number;
}
/** Transfer locations omit addresses; nested null fields are retained. */
export interface TransferLocation {
  lat: number | null;
  lon: number | null;
}
export interface Destination extends DestinationData {
  id: ItemId;
  city?: string;
  country?: string;
}
export interface Accommodation extends LocationFields {
  id: ItemId;
  name: string;
  start_day: DayIndex; // Check-in day.
  end_day: DayCount; // Exclusive checkout day.
  link?: string;
  note?: Markdown;
  cost?: Money;
}
export interface Transfer {
  id: ItemId;
  transport_mode: TransportMode;
  departure_city_id: CityId;
  arrival_city_id: CityId;
  day_index: DayIndex;
  departure_time: TransferTime; // Local clock; day_index supplies the trip day.
  arrival_time: TransferTime;
  departure_station?: string;
  arrival_station?: string;
  departure_location?: TransferLocation;
  arrival_location?: TransferLocation;
  vessel_number?: string;
  carrier?: string;
  note?: Markdown;
  cost?: Money;
}
export interface Activity extends LocationFields {
  id: ItemId;
  name: string;
  day_index: DayIndex;
  priority: Priority;
  rank: Rank;
  link?: string;
  description?: Markdown;
  cost?: Money;
}
export interface Note {
  id: ItemId;
  title: string;
  text?: Markdown;
  rank: Rank;
}
export interface DayExpense {
  id: ItemId;
  name: string;
  day_index: DayIndex;
  rank: Rank;
  link?: string;
  cost?: Money;
}
export interface Expense {
  id: ItemId;
  name?: string;
  cost: Money;
  budget_category_id?: number;
  budget_role?: "category_estimate" | "category_actual";
  activity_id?: ItemId;
  accommodation_id?: ItemId;
  transfer_id?: ItemId;
  day_expense_id?: ItemId;
}
export interface SectionRecords {
  destinations: Destination;
  accommodations: Accommodation;
  transfers: Transfer;
  activities: Activity;
  notes: Note;
  day_expenses: DayExpense;
  expenses: Expense;
  photos: TripPhoto;
}

export type PhotoEntityType = "activity" | "transfer" | "accommodation";
export interface PhotoAttachment {
  download_url: string; // Temporary direct HTTPS URL on an approved file host.
  file_id: string; // Stable across retries; unique and nonempty within the batch.
  mime_type?: string;
  file_name?: string;
}
export interface TripPhoto {
  id: UUID;
  file_name: string;
  url: string; // Processed display image.
  thumbnail_url: string;
  entity: { type: PhotoEntityType; id: ItemId; name: string };
}
export interface Page<T> {
  items: T[];
  total: number;
  next_offset: number | null;
}
export type TripSections<D extends Detail> = {
  [K in Section]?: Page<D extends "summary"
    ? Omit<SectionRecords[K], "text" | "description" | "note">
    : SectionRecords[K]>
};

export interface SearchTripsInput {
  query?: string; // Up to 200 characters.
  status?: SearchStatus; // Default: all.
  limit?: number; // Integer, 1..50; default: 20.
  offset?: number; // Nonnegative integer; default: 0.
}
export interface SearchTripsResult {
  trips: TripSummary[];
  next_offset: number | null;
}
export interface GetTripInput {
  trip_id: UUID;
  sections?: Section[]; // Default: destinations, accommodations, transfers, activities.
  days?: DayIndex[]; // Up to 30. Notes and general expenses remain trip-wide.
  detail?: Detail; // Default: summary.
  limit?: number; // Integer, 1..100 per section; default: 100.
  offset?: number; // Default: 0; applies independently to each section.
}
export type GetTripResult<D extends Detail = Detail> = {
  trip: TripSummary;
  revision: Revision;
  editable: boolean;
} & TripSections<D>;
export interface SearchCitiesInput {
  queries: string[]; // 1..20 entries, up to 100 characters each.
}
export interface City {
  id: CityId;
  name: string;
  name_ru: string | null;
  country: string;
  region: string | null;
  lat: number | null;
  lon: number | null;
}
export interface SearchCitiesResult {
  results: { query: string; cities: City[] }[]; // Query is the trimmed prefix before the first comma; up to ten cities.
}
export type PlacePurpose =
  | "activity" | "accommodation" | "airport" | "train_station"
  | "bus_station" | "ferry_terminal" | "transfer" | "address";
export interface PlaceQuery {
  query: string; // Trimmed length: 3..256 characters.
  purpose: PlacePurpose;
  city_id?: CityId; // Proximity bias and country filter; omit for worldwide search.
}
export interface SearchPlacesInput {
  queries: PlaceQuery[]; // 1..5.
  language?: "en" | "ru"; // Defaults to the connected user's locale.
}
export interface PlaceCandidate {
  name: string; // Airport selections include a verified IATA/ICAO prefix.
  address?: string;
  lat?: number;
  lon?: number; // Coordinates appear together for precise results.
  category?: string;
  airport_codes?: string[];
}
export interface PlaceSearchError {
  code: "search_unavailable" | "rate_limited" | "search_error";
  message: string;
}
export type PlaceSearchEntry = { index: number; query: string } & (
  | { places: PlaceCandidate[]; error?: never }
  | { error: PlaceSearchError; places?: never }
);
export interface SearchPlacesResult {
  results: PlaceSearchEntry[]; // Input order; up to five candidates per query.
}
export interface WriteOptions {
  request_id: RequestId;
  dry_run?: boolean;
}
export interface ExistingTripWriteOptions extends WriteOptions {
  trip_id: UUID;
  expected_revision: Revision;
}
export interface CreateTripInput extends WriteOptions {
  trip: TripCreate;
  items?: CreateItem[]; // Up to 100 operations.
}
export interface UpdateTripInput extends ExistingTripWriteOptions {
  trip?: TripPatch;
  items?: UpdateItem[]; // Up to 100 operations.
  move_day?: { from: DayIndex; to: DayIndex };
  recalculate_budget?: boolean;
}
export interface DeleteTripItemsInput extends ExistingTripWriteOptions {
  items: DeleteItem[]; // 1..100 operations.
}
export interface UploadTripPhotosInput extends ExistingTripWriteOptions {
  entity_type: PhotoEntityType;
  entity_id: ItemId;
  photos: PhotoAttachment[]; // 1..10; up to 25 MB per image.
}
export interface UploadTripPhotosResult {
  trip_id: UUID;
  url: string;
  revision: Revision;
  photos: TripPhoto[];
  dry_run?: true; // Preview files are removed and their IDs/URLs are temporary.
}
export interface ItemWriteResult {
  index: number;
  type: ItemType;
  id: ItemId;
  ref: string | null;
}
export interface WriteResult {
  trip_id: UUID;
  url: string;
  revision: Revision;
  results: ItemWriteResult[];
  dry_run?: true; // Preview IDs and revisions are temporary.
}
export type CreateTripResult = WriteResult;
export type UpdateTripResult = WriteResult;
export type DeleteTripItemsResult = WriteResult;

export interface ToolInputs {
  search_trips: SearchTripsInput;
  get_trip: GetTripInput;
  search_cities: SearchCitiesInput;
  search_places: SearchPlacesInput;
  create_trip: CreateTripInput;
  update_trip: UpdateTripInput;
  delete_trip_items: DeleteTripItemsInput;
  upload_trip_photos: UploadTripPhotosInput;
}
export interface ToolOutputs {
  search_trips: SearchTripsResult;
  get_trip: GetTripResult;
  search_cities: SearchCitiesResult;
  search_places: SearchPlacesResult;
  create_trip: CreateTripResult;
  update_trip: UpdateTripResult;
  delete_trip_items: DeleteTripItemsResult;
  upload_trip_photos: UploadTripPhotosResult;
}
export type ToolName = keyof ToolInputs;
export type ToolCall<N extends ToolName = ToolName> = N extends ToolName
  ? { name: N; arguments: ToolInputs[N] }
  : never;
export type ToolErrorCode =
  | "unknown_tool" | "invalid_arguments" | "validation_error" | "not_found" | "forbidden"
  | "insufficient_scope" | "revision_conflict" | "idempotency_conflict" | "text_edit_required"
  | "text_edit_conflict" | "linked_cost_confirmation_required" | "budget_recalculation_required"
  | "photo_download_failed" | "photo_upload_failed" | "photo_too_large";
export interface ToolError {
  code: ToolErrorCode;
  message?: string;
  path?: string;
  index?: number | null;
  fields?: JsonObject;
}
/** The tool output/error JSON is encoded inside content[0].text on the wire. */
export interface McpTextContent { type: "text"; text: string }
export type McpToolResult =
  | { content: [McpTextContent]; isError?: false }
  | {
      content: [McpTextContent];
      isError: true;
      _meta?: { "mcp/www_authenticate": string[] };
    };
export interface JsonRpcRequest<P = JsonObject> {
  jsonrpc: "2.0";
  id: string | number;
  method: string;
  params?: P;
}
export type ToolCallRequest<N extends ToolName = ToolName> =
  Omit<JsonRpcRequest<ToolCall<N>>, "method" | "params"> & {
    method: "tools/call";
    params: ToolCall<N>;
  };
export type JsonRpcResponse<R = McpToolResult> =
  | { jsonrpc: "2.0"; id: string | number; result: R }
  | { jsonrpc: "2.0"; id: string | number | null; error: { code: number; message: string } };
export interface ToolDefinition {
  name: ToolName;
  description: string;
  inputSchema: JsonObject;
  annotations: {
    readOnlyHint: boolean;
    destructiveHint: boolean;
    idempotentHint: true;
    openWorldHint: boolean;
  };
  _meta?: { "openai/fileParams": string[] };
  securitySchemes: { type: "oauth2"; scopes: Scope[] }[];
}
export interface ToolsListResult { tools: ToolDefinition[] }
export type ProtocolVersion = "2025-03-26" | "2025-06-18" | "2025-11-25";
export interface InitializeResult {
  protocolVersion: ProtocolVersion;
  capabilities: { tools: { listChanged: false } };
  serverInfo: { name: "hamster-travel"; version: "1.0.0" };
  instructions: string;
}
