import { createClient } from "npm:@supabase/supabase-js@2.49.10";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json; charset=utf-8",
};
const json = (value: unknown, status = 200) => new Response(
  JSON.stringify(value), { status, headers },
);
const RADIUS = 1500;
const EARTH = 6371000;
const distance = (a: number, b: number, c: number, d: number) => {
  const rad = (x: number) => x * Math.PI / 180;
  const t = Math.sin(rad(c - a) / 2) ** 2
    + Math.cos(rad(a)) * Math.cos(rad(c))
    * Math.sin(rad(d - b) / 2) ** 2;
  return 2 * EARTH * Math.asin(Math.sqrt(Math.min(1, Math.max(0, t))));
};
type Spot = {
  name: string; category: string; address: string;
  latitude: number; longitude: number; distance_m: number;
  score: number | null; url: string;
  source: "kakao" | "curated" | "community" | "osm";
  comment?: string; kakao_id?: string; rank?: number | null;
  /** Documented OSM/verified weekly schedule; absent for providers without hours. */
  opening_hours?: string | null;
  hours_source_url?: string | null;
  hours_source_label?: string | null;
  hours_checked_at?: string | null;
};
function categoryLabel(source: string) {
  if (/카페|커피|coffee|디저트/i.test(source)) return "카페";
  if (/베이커리|빵집|제과|bakery/i.test(source)) return "베이커리";
  return "식당";
}
function tidy(s: string): string { return s.replace(/\s+/g, "").toLowerCase(); }
function isDuplicate(a: Spot, b: Spot): boolean {
  return (Boolean(a.kakao_id) && a.kakao_id === b.kakao_id)
      || (tidy(a.name) === tidy(b.name)
          && distance(a.latitude, a.longitude, b.latitude, b.longitude) < 130);
}
async function kakaoQuery(
  key: string, url: URL, timeoutMs = 4500,
): Promise<Record<string, unknown> | null> {
  const ctrl = new AbortController();
  const timeout = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const r = await fetch(url, {
      headers: { Authorization: "KakaoAK " + key },
      signal: ctrl.signal,
    });
    if (!r.ok) {
      console.error("Kakao local search HTTP", r.status);
      return null;
    }
    return await r.json();
  } catch (e) {
    console.error("Kakao local search failed:", String(e));
    return null;
  } finally {
    clearTimeout(timeout);
  }
}
function fromKakao(d: Record<string, unknown>, lat: number, lon: number): Spot | null {
  const latitude = Number(d.y), longitude = Number(d.x);
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return null;
  const distance_m = Math.round(distance(lat, lon, latitude, longitude));
  if (distance_m > RADIUS) return null;
  const name = String(d.place_name ?? "").trim();
  if (name.length < 2) return null;
  const category = String(d.category_name ?? "");
  return {
    name, category: String(d.category_group_code ?? "") === "CE7"
      ? "카페" : categoryLabel(category),
    latitude, longitude,
    distance_m,
    address: String(d.road_address_name || d.address_name || ""),
    score: null,
    url: String(d.place_url || ""),
    source: "kakao",
    kakao_id: String(d.id || ""),
    opening_hours: null, // Kakao Local Search does not provide business hours.
  };
}
async function discover(key: string, lat: number, lon: number) {
  // Kakao Local REST: FD6 restaurants + CE7 cafes. Three pages per group.
  // Cache the result so revisiting a place does not requery the provider.
  const pages = await Promise.all(
    ["FD6", "CE7"].flatMap((category_group_code) =>
      [1, 2, 3].map(async (page) => {
        const url = new URL("https://dapi.kakao.com/v2/local/search/category.json");
        url.search = new URLSearchParams({
          category_group_code,
          x: String(lon), y: String(lat), radius: String(RADIUS),
          page: String(page), size: "15", sort: "distance",
        }).toString();
        return await kakaoQuery(key, url);
      })
    ),
  );
  const raw = pages.flatMap((p) => Array.isArray(p?.documents) ? p.documents : []);
  const spots: Spot[] = [];
  for (const d of raw) {
    const item = fromKakao(d, lat, lon);
    if (item && !spots.some((x) => isDuplicate(x, item))) spots.push(item);
  }
  return { spots, provider_available: pages.some((p) => p !== null) };
}


/** OpenStreetMap fallback, used only when nearby provider results are sparse. */
async function osmDiscover(lat: number, lon: number): Promise<{
  spots: Spot[]; provider_available: boolean;
}> {
  const query = '[out:json][timeout:8];('
    + 'nwr(around:1500,' + lat + ',' + lon
    + ')["amenity"~"^(restaurant|cafe|fast_food|food_court)$"];'
    + 'nwr(around:1500,' + lat + ',' + lon
    + ')["shop"~"^(bakery|pastry)$"];'
    + ');out center tags;';
  const sites = [
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
  ];
  for (const base of sites) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 6500);
    try {
      const response = await fetch(base + "?data=" + encodeURIComponent(query), {
        signal: ctrl.signal,
        headers: { "User-Agent": "CampingcarRoadmap/1.0" },
      });
      if (!response.ok) continue;
      const data = await response.json();
      if (!Array.isArray(data.elements)) continue;
      const spots: Spot[] = [];
      for (const el of data.elements) {
        const tags = el.tags ?? {};
        const name = String(tags["name:ko"] || tags.name || "").trim();
        if (name.length < 2) continue;
        const latitude = Number(el.lat ?? el.center?.lat);
        const longitude = Number(el.lon ?? el.center?.lon);
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) continue;
        const distance_m = Math.round(distance(lat, lon, latitude, longitude));
        if (distance_m > RADIUS) continue;
        const category = tags.shop === "bakery" || tags.shop === "pastry" ? "베이커리"
          : tags.amenity === "cafe" ? "카페" : "식당";
        const item: Spot = {
          name, category, latitude, longitude, distance_m,
          address: String(tags["addr:full"] || tags["addr:street"] || ""),
          score: null, source: "osm",
          url: "https://www.openstreetmap.org/" + el.type + "/" + el.id,
          opening_hours: String(tags.opening_hours || "").trim().slice(0, 160) || null,
        };
        if (!spots.some((x) => isDuplicate(x, item))) spots.push(item);
      }
      return { spots, provider_available: true };
    } catch (e) {
      console.warn("OSM restaurant fallback:", String(e));
    } finally {
      clearTimeout(timer);
    }
  }
  return { spots: [], provider_available: false };
}


type HourRow = { provider_key: string; name: string; address: string; opening_hours: string | null; source_url: string | null; source_label: string; checked_at: string; expires_at: string };
function hoursKey(s: Spot): string {
  if (s.kakao_id && /^\d+$/.test(s.kakao_id)) return "kakao:" + s.kakao_id;
  if (s.source === "osm" && s.url.startsWith("https://www.openstreetmap.org/")) return "osm:" + s.url;
  return "local:" + tidy(s.name).slice(0,100) + ":" + tidy(s.address).slice(0,200) + ":" + s.latitude.toFixed(4) + ":" + s.longitude.toFixed(4);
}

// Public KTO TourAPI restaurant detail lookup. Match both name and location,
// never attach hours from another restaurant in the same building.
async function ktoFoodCall(endpoint: string, params: Record<string,string>):Promise<Record<string,unknown>[]> {
  const key=Deno.env.get("KTO_TOUR_API_KEY")||"";
  if(!key)return [];
  let decoded=key;
  try{decoded=key.includes("%")?decodeURIComponent(key):key;}catch(_){}
  const u=new URL("https://apis.data.go.kr/B551011/KorService2/"+endpoint);
  u.search=new URLSearchParams({serviceKey:decoded,MobileOS:"ETC",MobileApp:"CampingcarRoadmap",_type:"json",...params}).toString();
  const c=new AbortController(),timer=setTimeout(()=>c.abort(),5500);
  try{
    const res=await fetch(u,{signal:c.signal,headers:{Accept:"application/json"}});
    if(!res.ok)throw Error("KTO HTTP "+res.status);
    const data=await res.json();
    if(String(data.response?.header?.resultCode)!=="0000")throw Error("KTO response error");
    const items=data.response?.body?.items?.item;
    return Array.isArray(items)?items:items&&typeof items==="object"?[items]:[];
  }finally{clearTimeout(timer);}
}
// Parse simple public schedules conservatively. Unspecified weekly closures
// or complicated seasonal hours are not silently interpreted as daily hours.
function ktoWeeklyHours(raw:unknown,closed:unknown):string|null{
  const h=String(raw??"").replace(/<[^>]*>/g," ").trim();
  const rest=String(closed??"").replace(/<[^>]*>/g," ").trim();
  if(!h||!rest)return null;
  const m=h.match(/^(?:매일\s*)?([01]?\d|2[0-3]):([0-5]\d)\s*[~～–—-]\s*([01]?\d|2[0-4]):([0-5]\d)(?:\s*\(\s*(?:라스트\s*오더|주문\s*마감|마지막\s*주문)\s*[:：]?\s*\d{1,2}:\d{2}\s*\))?$/);
  if(!m||(Number(m[3])===24&&m[4]!=="00"))return null;
  const hours=m[1].padStart(2,"0")+":"+m[2]+"-"+m[3].padStart(2,"0")+":"+m[4];
  if(hours.slice(0,5)===hours.slice(6))return null;
  if(/^(연중\s*무휴|없음|휴무\s*없음|매일\s*영업)$/.test(rest))return "Mo-Su "+hours;
  const off=rest.match(/^(?:매주\s*)?([월화수목금토일])요일(?:\s*(?:정기\s*)?휴무)?$/);
  if(!off)return null;
  const dayCodes=["Mo","Tu","We","Th","Fr","Sa","Su"];
  const d="월화수목금토일".indexOf(off[1]);
  return dayCodes.filter((_,i)=>i!==d).join(",")+" "+hours+"; "+dayCodes[d]+" off";
}
// Preserve documented complex schedules, but let the app report status as unknown.
// Do not convert an unspecified closing day into a claim of daily operation.
function ktoPublishedHours(raw:unknown,closed:unknown):string|null {
  const regular=ktoWeeklyHours(raw,closed);
  if(regular)return regular;
  const clean=(v:unknown)=>String(v??"").replace(/<br\s*\/?\s*>/gi,"\n").replace(/<[^>]*>/g," ").replace(/[ \t]+/g," ").trim();
  const h=clean(raw),rest=clean(closed);
  if(!/\d{1,2}:\d{2}|\d{1,2}시|24시간/.test(h))return null;
  return (h+(rest?"\n휴무: "+rest:"\n휴무일 미확인")).slice(0,200);
}
async function enrichKtoHours(db:ReturnType<typeof createClient>,placeId:string,spots:Spot[],known:Map<string,HourRow>,lat:number,lon:number){
  const missing=spots.filter(x=>!x.opening_hours&&!known.get(hoursKey(x))?.opening_hours);
  if(!missing.length||!Deno.env.get("KTO_TOUR_API_KEY"))return;
  // Claim a short lease to prevent concurrent queries. Failed upstream calls
  // can be retried after an hour, successful scans after 24 hours.
  const marker="kto-scan-v3:"+placeId;
  const now=new Date(),lease=new Date(now.getTime()+3600000).toISOString();
  const {data:reclaimed,error:claimError}=await db.from("nearby_food_verified_hours")
    .update({checked_at:now.toISOString(),expires_at:lease}).eq("provider_key",marker)
    .lte("expires_at",now.toISOString()).select("provider_key");
  if(claimError)return;
  if(!reclaimed?.length){
    const {data:claimed,error}=await db.from("nearby_food_verified_hours").upsert({
      provider_key:marker,name:"KTO scan",address:"",opening_hours:null,source_url:null,
      source_label:"KTO lookup quota marker",checked_at:now.toISOString(),expires_at:lease
    },{onConflict:"provider_key",ignoreDuplicates:true}).select("provider_key");
    if(error||!claimed?.length)return;
  }
  const rows=await ktoFoodCall("locationBasedList2",{mapX:String(lon),mapY:String(lat),radius:String(RADIUS),contentTypeId:"39",numOfRows:"100",pageNo:"1",arrange:"E"});
  const normalize=(v:unknown)=>String(v??"").normalize("NFKC").replace(/[\s()（）·]/g,"").toLowerCase();
  const match=(spot:Spot,candidates:Record<string,unknown>[])=>{
    const unique=new Map<string,Record<string,unknown>>();
    for(const r of candidates){
      const id=String(r.contentid??"");
      if(/^\d+$/.test(id)&&normalize(r.title)===normalize(spot.name)&&
         distance(spot.latitude,spot.longitude,Number(r.mapy),Number(r.mapx))<100)unique.set(id,r);
    }
    return unique.size===1?{spot,id:[...unique.keys()][0]}:null;
  };
  const matches=missing.flatMap(spot=>{const found=match(spot,rows);return found?[found]:[];});
  const unmatched=missing.filter(spot=>!matches.some(x=>x.spot===spot));
  let savedCount=0,failedCount=0;
  // Bounded keyword fallback on the official API, with daily rotation.
  const start=unmatched.length?Math.floor(Date.now()/86400000)*4%unmatched.length:0;
  const next=[...unmatched.slice(start),...unmatched.slice(0,start)].slice(0,4);
  await Promise.all(next.map(async spot=>{
    try {
      const hits=await ktoFoodCall("searchKeyword2",{keyword:spot.name,contentTypeId:"39",numOfRows:"30",pageNo:"1"});
      const found=match(spot,hits);
      if(found)matches.push(found);
    }catch(e){failedCount++;console.warn("kto_keyword_hours",String(e).slice(0,120));}
  }));
  matches.splice(5);
  // Bound simultaneous requests to reduce upstream throttling.
  for(let offset=0;offset<matches.length;offset+=5)await Promise.all(matches.slice(offset,offset+5).map(async({spot,id})=>{
    try{
      const d=(await ktoFoodCall("detailIntro2",{contentId:id,contentTypeId:"39"}))[0];
      const hours=ktoPublishedHours(d?.opentimefood,d?.restdatefood);
      if(!hours)return;
      const now=new Date(),url="https://www.data.go.kr/data/15101578/openapi.do";
      const row={provider_key:hoursKey(spot),name:spot.name,address:spot.address,opening_hours:hours,source_url:url,source_label:"한국관광공사 TourAPI (콘텐츠 "+id+")",checked_at:now.toISOString(),expires_at:new Date(now.getTime()+30*86400000).toISOString()};
      const {error}=await db.from("nearby_food_verified_hours").update(row).eq("provider_key",row.provider_key).lte("expires_at",now.toISOString());
      if(error)return;
      const {error:insertError}=await db.from("nearby_food_verified_hours").upsert(row,{onConflict:"provider_key",ignoreDuplicates:true});
      if(insertError)return;
      spot.opening_hours=hours;spot.hours_source_url=url;spot.hours_source_label=row.source_label;spot.hours_checked_at=row.checked_at;savedCount++;
    }catch(e){failedCount++;console.warn("kto_hours_detail",String(e).slice(0,120));}
  }));
  if(failedCount===0)await db.from("nearby_food_verified_hours").update({expires_at:new Date(Date.now()+86400000).toISOString()}).eq("provider_key",marker).eq("expires_at",lease);
  console.info("kto_hours_lookup",JSON.stringify({requested:missing.length,matched:matches.length,saved:savedCount,failed:failedCount}));
}

// No paid AI or automatic external AI requests. Only published, verified cached hours.
// Authorized ordered data feed adapter. Array order is authoritative; never
// sort by score, distance, or user rating. No AI and no guessed rankings.
type OrderEntry = {name:string; aliases?:string[]; opening_hours?:string; url?:string; score?:number};
function regionQuery(address:string):string {
  const parts = address.trim().split(/\s+/);
  const end = parts.findIndex((p,i)=>i>0 && /(?:읍|면|동|리)$/.test(p));
  return (end>=0 ? parts.slice(0,end+1).join(" ") : parts.slice(0,3).join(" ")).trim();
}
function entryNames(e:OrderEntry):string[] {
  return [e.name,...(Array.isArray(e.aliases)?e.aliases:[])].filter(x=>typeof x==="string"&&x.length>1).map(tidy);
}
async function originalOrder(db:ReturnType<typeof createClient>,placeId:string,address:string,lat:number,lon:number) {
  const {data:cached,error}=await db.from("nearby_food_original_order").select("*").eq("place_id",placeId).maybeSingle();
  if(error)console.warn("original_rank_cache",error.message);
  const query=regionQuery(address);
  const endpoint=Deno.env.get("DININGCODE_ORDERED_FEED_URL");
  const key=Deno.env.get("DININGCODE_ORDERED_FEED_TOKEN");
  // Enable only with an authorized data provider; no assumed public API.
  if(endpoint&&key&&query&&(!cached||!Array.isArray(cached.entries)||cached.entries.length<20||Date.now()-Date.parse(cached.checked_at)>86400000)){
    try{
      const url=new URL(endpoint);
      if(url.protocol!=="https:")throw Error("invalid_feed_url");
      url.searchParams.set("query",query);url.searchParams.set("latitude",String(lat));url.searchParams.set("longitude",String(lon));url.searchParams.set("radius_m",String(RADIUS));
      const res=await fetch(url,{headers:{Authorization:"Bearer "+key,Accept:"application/json"},signal:AbortSignal.timeout(6500)});
      if(!res.ok)throw Error("ordered_feed_http_"+res.status);
      const payload=await res.json();
      if(!Array.isArray(payload.entries)||payload.entries.length===0||payload.entries.length>100||payload.entries.some((e:OrderEntry)=>!e||typeof e.name!=="string"||!e.name.trim()))throw Error("invalid_ordered_feed");
      const source_url="https://www.diningcode.com/list.dc?query="+encodeURIComponent(query);
      const row={place_id:placeId,source_query:query,source_url,entries:payload.entries,checked_at:new Date().toISOString()};
      const {error:writeError}=await db.from("nearby_food_original_order").upsert(row);
      if(writeError)console.warn("ordered_feed_cache",writeError.message);
      return row;
    }catch(e){console.warn("ordered_feed_unavailable",String(e).slice(0,100));}
  }
  return cached;
}
async function enrichHours(db: ReturnType<typeof createClient>, _placeId: string, spots: Spot[],lat:number,lon:number) {
  const keys=spots.map(hoursKey);
  if(!keys.length)return;
  const {data:saved,error}=await db.from("nearby_food_verified_hours").select("*").in("provider_key",keys).gt("expires_at",new Date().toISOString());
  if(error){console.warn("food_hours_cache",error.message);return;}
  const known=new Map<string,HourRow>((saved||[]).map((r:HourRow)=>[r.provider_key,r]));
  for(const spot of spots){
    const row=known.get(hoursKey(spot));
    if(row?.opening_hours && tidy(row.name)===tidy(spot.name)){
      spot.opening_hours=row.opening_hours;
      spot.hours_source_url=row.source_url;
      spot.hours_source_label=row.source_label;
      spot.hours_checked_at=row.checked_at;
    }
  }
  try { await enrichKtoHours(db,_placeId,spots,known,lat,lon); } catch(e) { console.warn('kto_hours',String(e).slice(0,120)); }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const authorization = req.headers.get("authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return json({ error: "unauthorized" }, 401);
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const kakao = Deno.env.get("KAKAO_REST_API_KEY") ?? "";
    if (!supabaseUrl || !anon || !service) return json({ error: "server_configuration" }, 503);

    const userDb = createClient(supabaseUrl, anon, {
      global: { headers: { Authorization: authorization } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: who, error: authErr } = await userDb.auth.getUser();
    if (authErr || !who.user) return json({ error: "unauthorized" }, 401);
    const adminDb = createClient(supabaseUrl, service, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const body = await req.json().catch(() => ({}));
    const placeId = String(body.place_id ?? "");
    if (!/^[0-9a-f]{8}-[0-9a-f-]{27,36}$/i.test(placeId)) {
      return json({ error: "invalid_place" }, 400);
    }
    const { data: place, error: placeError } = await userDb.from("places")
      .select("id, latitude, longitude, address, approval_status")
      .eq("id", placeId).single();
    if (placeError || !place || place.approval_status !== "approved") {
      return json({ error: "place_not_found" }, 404);
    }
    const lat = Number(place.latitude), lon = Number(place.longitude);
    const latDelta = RADIUS / 110000;
    const lonDelta = RADIUS / (110000 * Math.max(0.1, Math.cos(lat * Math.PI / 180)));
    const mode = String(body.mode || "list");
    if (mode === "lookup") {
      const query = String(body.query ?? "").trim().slice(0, 80);
      if (query.length < 2) return json({ error: "query_too_short" }, 400);
      let spots: Spot[] = [];
      let providerAvailable = false;
      if (kakao) {
        const url = new URL("https://dapi.kakao.com/v2/local/search/keyword.json");
        url.search = new URLSearchParams({
          query, x: String(lon), y: String(lat),
          radius: String(RADIUS), size: "15", sort: "distance",
        }).toString();
        const data = await kakaoQuery(kakao, url);
        if (data) {
          providerAvailable = true;
          const raw = Array.isArray(data.documents) ? data.documents : [];
          spots = raw.filter((d) => ["FD6", "CE7"].includes(
            String(d.category_group_code || ""),
          )).map((d) => fromKakao(d, lat, lon)).filter(
            (x): x is Spot => x !== null,
          );
        }
      }
      if (!spots.length) {
        const osm = await osmDiscover(lat, lon);
        providerAvailable ||= osm.provider_available;
        const requested = tidy(query);
        spots = osm.spots.filter((x) => tidy(x.name).includes(requested)
          || requested.includes(tidy(x.name)));
      }
      if (!providerAvailable) return json({ error: "search_unavailable" }, 503);
      return json({ spots: spots.slice(0, 12) });
    }
    if (mode !== "list") return json({ error: "unknown_mode" }, 400);

    const { data: cached } = await adminDb.from("nearby_food_cache")
      .select("latitude,longitude,results,expires_at")
      .eq("place_id", placeId).maybeSingle();
    const isFresh = cached &&
      Math.abs(Number(cached.latitude) - lat) < 0.000001 &&
      Math.abs(Number(cached.longitude) - lon) < 0.000001 &&
      new Date(String(cached.expires_at)).getTime() > Date.now() &&
      Array.isArray(cached.results) &&
      // Invalidate v2 cached spots once to fetch actual OSM business hours.
      cached.results.every((item: Spot) =>
        Object.prototype.hasOwnProperty.call(item, "opening_hours") && (item as Spot & { search_radius_m?: number }).search_radius_m === RADIUS);
    let discovered: Spot[] = isFresh ? cached.results as Spot[] : [];
    let providerAvailable = Boolean(isFresh);
    if (!isFresh) {
      const kakaoFound = kakao
        ? await discover(kakao, lat, lon)
        : { spots: [] as Spot[], provider_available: false };
      // Obtain business-hour tags even in dense areas with plenty of
      // Kakao results, as Kakao's public Local Search omits hours.
      const osmFound = await osmDiscover(lat, lon);
      providerAvailable = kakaoFound.provider_available || osmFound.provider_available;
      if (providerAvailable) {
        discovered = [...kakaoFound.spots];
        for (const item of osmFound.spots) {
          const match = discovered.find((r) => isDuplicate(r, item));
          if (match) {
            if (!match.opening_hours && item.opening_hours) {
              match.opening_hours = item.opening_hours;
              match.hours_source_label='OpenStreetMap 등록 영업시간';
              match.hours_source_url=item.url;
            }
          } else {
            discovered.push(item);
          }
        }
        const now = Date.now();
        await adminDb.from("nearby_food_cache").upsert({
          place_id: placeId, latitude: lat, longitude: lon,
          results: discovered.map(item => ({...item, search_radius_m: RADIUS})), fetched_at: new Date(now).toISOString(),
          expires_at: new Date(now + (discovered.length===0?15*60*1000:7*24*60*60*1000)).toISOString(),
        });
      } else if (Array.isArray(cached?.results) &&
        Math.abs(Number(cached.latitude)-lat)<0.000001 &&
        Math.abs(Number(cached.longitude)-lon)<0.000001) {
        discovered = cached.results as Spot[];
      }
    }
    // The old RPC did not expose manually verified business hours, so
    // scored places became "영업시간 정보 없음" even when a source was known.
    // Read scored and hours-enriched records together. Bounding box is only
    // an index-friendly prefilter; final 1000 m Haversine filter is required.
    const { data: rated, error: ratedErr } = await userDb
      .from("diningcode_restaurants")
      .select("name,category,address,latitude,longitude,diningcode_score,diningcode_url,opening_hours,hours_source_url,hours_checked_at")
      .eq("active", true)
      .gte("latitude", lat - latDelta).lte("latitude", lat + latDelta)
      .gte("longitude", lon - lonDelta).lte("longitude", lon + lonDelta)
      .limit(100);
    if (ratedErr) console.warn("verified_food_lookup", ratedErr.message);
    const scored: Spot[] = (rated || []).map((r) => ({
      name: String(r.name), category: String(r.category),
      address: String(r.address), latitude: Number(r.latitude),
      longitude: Number(r.longitude),
      distance_m: Math.round(distance(lat, lon, Number(r.latitude), Number(r.longitude))),
      score: typeof r.diningcode_score === "number" ? r.diningcode_score : null,
      url: String(r.diningcode_url || ""), source: "curated" as const,
      opening_hours: typeof r.opening_hours === "string" ? r.opening_hours : null,
      hours_source_url: r.hours_source_url ?? null,
      hours_checked_at: r.hours_checked_at ?? null,
    })).filter((r) => r.distance_m <= RADIUS);
    const { data: recommendations, error: recError } = await userDb
      .from("food_recommendations")
      .select("name,category,address,latitude,longitude,comment")
      .eq("status", "approved")
      .gte("latitude", lat - latDelta).lte("latitude", lat + latDelta)
      .gte("longitude", lon - lonDelta).lte("longitude", lon + lonDelta)
      .limit(100);
    if (recError) console.warn("approved_food_lookup", recError.message);
    const community: Spot[] = (recommendations || []).map((r) => ({
      name: String(r.name), category: String(r.category),
      address: String(r.address), latitude: Number(r.latitude),
      longitude: Number(r.longitude),
      distance_m: Math.round(distance(lat, lon, Number(r.latitude), Number(r.longitude))),
      score: null, url: "", source: "community" as const,
      comment: String(r.comment || ""),
      opening_hours: null,
    })).filter((r) => r.distance_m <= RADIUS);

    const all: Spot[] = [];
    // Curated scores take precedence. A community-approved business is next,
    // then location-discovered spots, with no invented review scores.
    for (const source of [scored, community, discovered]) for (const item of source) {
      // Recalculate for this place, including older cached entries.
      if(!Number.isFinite(item.latitude)||!Number.isFinite(item.longitude))continue;
      item.distance_m=Math.round(distance(lat,lon,item.latitude,item.longitude));
      if (item.distance_m > RADIUS) continue;
      const matching = all.find((r) => isDuplicate(r, item));
      if (matching) {
        if (!matching.kakao_id && item.kakao_id) matching.kakao_id=item.kakao_id;
        // Score-ranked entries and approved recommendations are preferred,
        // but inherit an actual weekly schedule from the OSM source.
        if (!matching.opening_hours && item.opening_hours) {
          matching.opening_hours = item.opening_hours;
        }
      } else {
        all.push(item);
      }
    }
    const snapshot = await originalOrder(adminDb,placeId,String(place.address||""),lat,lon);
    const entries:OrderEntry[] = Array.isArray(snapshot?.entries) ? snapshot.entries : [];
    const ranked:Spot[] = [];
    // Resolve every source entry against nearby POIs. A missing coordinate does
    // not move later source positions up; radius remains a hard constraint.
    const resolveEntry = async (entry: OrderEntry, i: number): Promise<Spot|null> => {
      const names=entryNames(entry);
      const matching=all.filter(x=>names.includes(tidy(x.name)));
      let spot:Spot|undefined=matching.length===1?matching[0]:undefined;
      if(!spot&&kakao&&names.length){
        try{
          const url=new URL("https://dapi.kakao.com/v2/local/search/keyword.json");
          url.search=new URLSearchParams({query:entry.name,x:String(lon),y:String(lat),radius:String(RADIUS),size:"15",sort:"accuracy"}).toString();
          const data=await kakaoQuery(kakao,url);
          const raw=Array.isArray(data?.documents)?data.documents:[];
          const hits=raw.map(d=>fromKakao(d,lat,lon)).filter((x):x is Spot=>x!==null&&names.includes(tidy(x.name)));
          if(hits.length===1)spot=hits[0];
        }catch(e){console.warn("rank_place_match",String(e).slice(0,100));}
      }
      if(!spot||spot.distance_m>RADIUS)return null;
      const hours=typeof entry.opening_hours==="string"&&entry.opening_hours.length<=200?entry.opening_hours:spot.opening_hours;
      return {...spot,source:"curated" as const,rank:i+1,score:Number.isFinite(entry.score)?entry.score!:spot.score,opening_hours:hours};
    };
    // Continue down the same source list until 20 in-radius unique matches.
    for(let offset=0;offset<entries.length&&ranked.length<20;offset+=10){
      const batch=entries.slice(offset,offset+10);
      const resolved=await Promise.all(batch.map((entry,i)=>resolveEntry(entry,offset+i)));
      for(const item of resolved){
        if(item&&!ranked.some(x=>isDuplicate(x,item)))ranked.push(item);
        if(ranked.length>=20)break;
      }
    }
    // Keep verified DiningCode positions intact. Discovery results are
    // clearly unranked, never relabelled as DiningCode recommendations.
    const fallback=all.filter(x=>!ranked.some(r=>isDuplicate(r,x)))
      .sort((a,b)=>{
        const priority=(x:Spot)=>x.source==="community"?0:x.source==="curated"?1:2;
        return priority(a)-priority(b)||a.distance_m-b.distance_m||a.name.localeCompare(b.name,"ko");
      })
      .map(x=>({...x,rank:null,score:null})).slice(0,20-ranked.length);
    const selected=[...ranked,...fallback];
    if(selected.length===0 && (!providerAvailable || ratedErr || recError))
      return json({error:"nearby_search_unavailable"},503);
    try { await enrichHours(adminDb,placeId,selected,lat,lon); } catch(e) { console.warn("food_hours_enrichment",String(e)); }
    return json({
      spots:selected, radius_m:RADIUS,max_results:20,scored_count:ranked.length,
      ordering:"diningcode_original_search_order",
      source_status:ranked.length===20?"ok":ranked.length>0?"partial":entries.length>0?"unmatched":"unavailable",
      discovered_count:discovered.length,
      hours_available_count:selected.filter(x=>Boolean(x.opening_hours)).length,
      unranked_count:fallback.length,
      discovery_status:providerAvailable?"ok":discovered.length?"cached":"unavailable",
      source_entry_count:entries.length,
      source_query:snapshot?.source_query??regionQuery(String(place.address||"")),
      source_url:snapshot?.source_url??null,
      source_checked_at:snapshot?.checked_at??null,
      cache_hit:Boolean(isFresh),
    });
  } catch (e) {
    console.error("nearby-food:", String(e));
    return json({ error: "nearby_food_failed" }, 500);
  }
});
