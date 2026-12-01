import {createClient} from 'https://esm.sh/@supabase/supabase-js@2';
const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
const respond=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{'content-type':'application/json','cache-control':'no-store'}});
const publisher='pub-4393751265116181';
function day(d:Date){return {year:d.getUTCFullYear(),month:d.getUTCMonth()+1,day:d.getUTCDate()};}
function offset(n:number,zone:string){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());const v=(k:string)=>Number(parts.find(p=>p.type===k)?.value);return new Date(Date.UTC(v('year'),v('month')-1,v('day')+n));}
function parseReport(raw:string) {
 const decoded=JSON.parse(raw);
 const messages=Array.isArray(decoded)?decoded:[decoded];
 let earning=0,impressions=0,clicks=0,requests=0,currency='',header=false,footer=false,rows=0;
 function metric(m:any,key:string,field:string,divisor=1) {
   const v=m[key]?.[field];
   if(v===undefined||v===null||!Number.isFinite(Number(v))) throw new Error('Missing metric: '+key);
   return Number(v)/divisor;
 }
 for(const obj of messages) {
   if(obj.header){header=true;currency=obj.header.localizationSettings?.currencyCode||currency;}
   if(obj.footer){footer=true;if(Number(obj.footer.matchingRowCount||0)>0&&rows===0)throw new Error('Report rows missing');}
   if(!obj.row)continue;
   const m=obj.row.metricValues;
   if(!m)throw new Error('Report metrics missing');
   earning+=metric(m,'ESTIMATED_EARNINGS','microsValue',1000000);
   impressions+=metric(m,'IMPRESSIONS','integerValue');
   clicks+=metric(m,'CLICKS','integerValue');
   requests+=metric(m,'AD_REQUESTS','integerValue');
   rows++;
 }
 if(!header||!footer||!currency)throw new Error('Incomplete AdMob response');
 return {earnings:earning,impressions,clicks,requests,ecpm:impressions>0?earning*1000/impressions:0,currency};
}
async function report(access:string,start:Date,end:Date){
 const res=await fetch('https://admob.googleapis.com/v1/accounts/'+publisher+'/networkReport:generate',{method:'POST',headers:{Authorization:'Bearer '+access,'content-type':'application/json'},body:JSON.stringify({reportSpec:{dateRange:{startDate:day(start),endDate:day(end)},dimensions:['APP'],dimensionFilters:[{dimension:'APP',matchesAny:{values:['ca-app-pub-4393751265116181~3875944017']}}],metrics:['ESTIMATED_EARNINGS','IMPRESSIONS','CLICKS','AD_REQUESTS']}})});
 const raw=await res.text();if(!res.ok)throw new Error('AdMob API '+res.status+': '+raw.slice(0,350));
 return parseReport(raw);
}
Deno.serve(async req=>{
 if(req.method!=='POST')return respond({message:'POST only'},405);
 const bearer=(req.headers.get('Authorization')||'').replace(/^Bearer\s+/i,'');
 if(!bearer)return respond({message:'로그인 필요'},401);
 const {data:{user},error}=await db.auth.getUser(bearer);
 if(error||!user)return respond({message:'인증 실패'},401);
 const {data:profile}=await db.from('profiles').select('role,username').eq('id',user.id).maybeSingle();
 if(profile?.role!=='admin'||profile?.username?.toLowerCase()!=='administrator')return respond({message:'관리자 전용'},403);
 const {data:record}=await db.from('admob_tokens').select('refresh_token').eq('admin_id',user.id).maybeSingle();
 if(!record)return respond({connected:false,message:'Google AdMob 계정을 연결해야 합니다.'});
 const clientId=Deno.env.get('ADMOB_CLIENT_ID')||'',secret=Deno.env.get('ADMOB_CLIENT_SECRET')||'';
 if(!clientId||!secret)return respond({connected:false,message:'Google OAuth 설정 누락'});
 const tokenRes=await fetch('https://oauth2.googleapis.com/token',{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams({client_id:clientId,client_secret:secret,refresh_token:record.refresh_token,grant_type:'refresh_token'})});
 const token=await tokenRes.json();
 if(!tokenRes.ok)return respond({connected:false,message:'Google 인증 만료. 다시 연결해 주세요.'});
 try{
  const accountRes=await fetch('https://admob.googleapis.com/v1/accounts/'+publisher,{headers:{Authorization:'Bearer '+token.access_token}});
  if(!accountRes.ok)throw new Error('AdMob account '+accountRes.status);
  const account=await accountRes.json();const zone=account.reportingTimeZone;if(!zone)throw new Error('AdMob reporting time zone missing');
  const today=offset(0,zone),yesterday=offset(-1,zone),last7=offset(-6,zone),firstMonth=new Date(Date.UTC(today.getUTCFullYear(),today.getUTCMonth(),1)),lastMonthStart=new Date(Date.UTC(today.getUTCFullYear(),today.getUTCMonth()-1,1)),lastMonthEnd=offset(-today.getUTCDate(),zone);
  const [a,b,c,d,e]=await Promise.all([report(token.access_token,today,today),report(token.access_token,yesterday,yesterday),report(token.access_token,last7,today),report(token.access_token,firstMonth,today),report(token.access_token,lastMonthStart,lastMonthEnd)]);
  return respond({connected:true,report:{today:a.earnings,yesterday:b.earnings,last7Days:c.earnings,thisMonth:d.earnings,lastMonth:e.earnings,impressions:d.impressions,clicks:d.clicks,ecpm:d.ecpm,requests:d.requests,currency:d.currency,reportingTimeZone:zone,updatedAt:new Date().toISOString()}});
 }catch(e){return respond({connected:true,message:'AdMob 보고서 조회 오류: '+String(e)},502);}
});
