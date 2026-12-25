"""«الشروحات التعليمية» — the three doors (owner 22-12c).

  /tutorials                    the users' app (signed-in user)
  /partners/tutorials           the marketers' app (signed-in marketer)
  /partners/tutorials/open      its own lessons only, on the sign-in page
  /admin/partners/tutorials/…   FYONA Control (through its bridge)
  /tutorials/player             the small page both apps open to play a
                                video from YouTube (no data of ours in it)
"""
from __future__ import annotations

from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user_uuid, require_admin_perm
from app.api.responses import ok
from app.core.database import get_db
from app.domain.entities.partner_entities import Partner
from app.domain.services import tutorials as T

from .partners import current_partner

router = APIRouter(tags=["Tutorials"])
READ = require_admin_perm("subscription_requests", "read")
WRITE = require_admin_perm("subscription_requests", "update")
ADMIN = "/admin/partners/tutorials"


def _fail(exc: T.TutorialError):
    raise HTTPException(status_code=exc.status, detail=exc.message)


def _tracks(platform: str) -> list:
    """A phone shows the phone's business tutorials, a computer the computer's."""
    return ["personal", "business_desktop" if platform == "desktop" else "business_mobile"]


# ── viewers ──

@router.get("/tutorials")
async def user_tutorials(platform: str = Query("mobile", pattern="^(mobile|desktop)$"),
                         _user: UUID = Depends(get_current_user_uuid), db: AsyncSession = Depends(get_db)):
    return ok({"lists": await T.for_viewer(db, "users", _tracks(platform))})


@router.get("/partners/tutorials")
async def partner_tutorials(_p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    return ok({"lists": await T.for_viewer(db, "partners")})


@router.get("/partners/tutorials/open")
async def open_partner_tutorials(db: AsyncSession = Depends(get_db)):
    """Before signing in: how the marketers' app itself works, nothing else."""
    return ok({"lists": await T.for_viewer(db, "partners", ["partners_app"])})


# ── administration ──

class SwitchIn(BaseModel):
    audience: str
    track: str
    enabled: bool
    actor: Optional[str] = None


class SectionIn(BaseModel):
    audience: str
    track: str
    title_ar: str = Field(..., max_length=200)
    title_en: Optional[str] = Field(None, max_length=200)
    actor: Optional[str] = None


class SectionEdit(BaseModel):
    title_ar: Optional[str] = Field(None, max_length=200)
    title_en: Optional[str] = Field(None, max_length=200)


class VideoIn(BaseModel):
    title_ar: Optional[str] = Field(None, max_length=300)
    title_en: Optional[str] = Field(None, max_length=300)
    about_ar: Optional[str] = Field(None, max_length=800)
    about_en: Optional[str] = Field(None, max_length=800)
    url: Optional[str] = Field(None, max_length=500)
    chapters: Optional[list[dict]] = None
    duration_sec: Optional[str] = Field(None, max_length=12)
    actor: Optional[str] = None


class OrderIn(BaseModel):
    kind: str = Field(..., pattern="^(sections|videos)$")
    ids: list[str] = Field(..., max_length=200)


@router.get(ADMIN)
async def admin_tree(db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok(await T.admin_tree(db))


@router.put(ADMIN + "/switch")
async def admin_switch(body: SwitchIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        await T.set_switch(db, body.audience, body.track, body.enabled, body.actor)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم الحفظ")


@router.post(ADMIN + "/sections")
async def admin_add_section(body: SectionIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        await T.add_section(db, body.audience, body.track, body.title_ar, body.title_en or "", body.actor)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تمت إضافة القسم")


@router.put(ADMIN + "/sections/{section_id}")
async def admin_edit_section(section_id: str, body: SectionEdit, db: AsyncSession = Depends(get_db),
                             _=Depends(WRITE)):
    try:
        await T.edit_section(db, section_id, body.model_dump(exclude_unset=True))
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم الحفظ")


@router.delete(ADMIN + "/sections/{section_id}")
async def admin_delete_section(section_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        await T.delete_section(db, section_id)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم حذف القسم")


@router.post(ADMIN + "/sections/{section_id}/videos")
async def admin_add_video(section_id: str, body: VideoIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    change = body.model_dump(exclude_unset=True)
    actor = change.pop("actor", None)
    try:
        await T.add_video(db, section_id, change, actor)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تمت إضافة الفيديو")


@router.put(ADMIN + "/videos/{video_id}")
async def admin_edit_video(video_id: str, body: VideoIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    change = body.model_dump(exclude_unset=True)
    change.pop("actor", None)
    try:
        await T.edit_video(db, video_id, change)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم الحفظ")


@router.delete(ADMIN + "/videos/{video_id}")
async def admin_delete_video(video_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        await T.delete_video(db, video_id)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم حذف الفيديو")


@router.put(ADMIN + "/order")
async def admin_order(body: OrderIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        await T.reorder(db, body.kind, body.ids)
    except T.TutorialError as exc:
        _fail(exc)
    await db.commit()
    return ok(await T.admin_tree(db), "تم حفظ الترتيب")


# ── the player page ──

PLAYER = """<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<link rel="preconnect" href="https://www.youtube.com"><link rel="preconnect" href="https://i.ytimg.com">
<link rel="preconnect" href="https://www.google.com"><link rel="dns-prefetch" href="https://googlevideo.com">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p,iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
</head><body><div id="p"></div><script>
var q=new URLSearchParams(location.search),player=null,ready=false,last='',began=false,want='';
function send(o){var s=JSON.stringify(o);if(o.t!=='time')document.documentElement.setAttribute('data-last',o.t+(o.s!==undefined?':'+o.s:'')+(o.code!==undefined?':'+o.code:''));
 try{if(window.Fyona&&Fyona.postMessage){Fyona.postMessage(s);return}}catch(e){}
 try{if(window.chrome&&chrome.webview){chrome.webview.postMessage(s);return}}catch(e){}}
function tick(){if(!ready)return;var o={t:'time',pos:player.getCurrentTime()||0,dur:player.getDuration()||0,
 buf:player.getVideoLoadedFraction()||0,rate:player.getPlaybackRate()||1,q:player.getPlaybackQuality()||''};
 var s=JSON.stringify(o);if(s!==last){last=s;send(o)}}
function onYouTubeIframeAPIReady(){player=new YT.Player('p',{videoId:q.get('v'),host:'https://www.youtube-nocookie.com',
 playerVars:{autoplay:1,playsinline:1,rel:0,modestbranding:1,controls:0,disablekb:1,fs:0,iv_load_policy:3,
  start:parseInt(q.get('s')||'0'),hl:q.get('hl')||'ar',origin:location.origin},
 events:{onReady:function(){ready=true;send({t:'ready',dur:player.getDuration()||0,
   rates:player.getAvailablePlaybackRates()||[1]});player.playVideo();setInterval(tick,400);
   setTimeout(function(){if(!began){try{player.mute();player.playVideo();send({t:'muted'})}catch(e){}}},4000)},
  onStateChange:function(e){if(e.data===1||e.data===3)began=true;send({t:'state',s:e.data,levels:player.getAvailableQualityLevels()||[]});if(e.data===1&&!want)quiet()},
  onApiChange:function(){if(!want)quiet()},
  onPlaybackQualityChange:function(e){send({t:'quality',q:e.data})},
  onError:function(e){send({t:'error',code:e.data})}}})}
function cmd(c,a){if(!ready)return;
 if(c==='play')player.playVideo();else if(c==='pause')player.pauseVideo();
 else if(c==='seek')player.seekTo(a,true);else if(c==='rate')player.setPlaybackRate(a);
 else if(c==='unmute'){player.unMute();player.playVideo()}
 else if(c==='quality'){if(!a||a==='auto'){try{player.setPlaybackQualityRange('default','default')}catch(e){}try{player.setPlaybackQuality('default')}catch(e){}}
  else{try{player.setPlaybackQualityRange(a,a)}catch(e){}try{player.setPlaybackQuality(a)}catch(e){}}}
 else if(c==='cc'){want=a||'';captions(want)}}
/* Off until the viewer asks (owner 25-12c): YouTube starts captions by its
   own memory of the browser, so they are taken down each time it tries. */
function quiet(){var on=false;try{on=(player.getOptions()||[]).indexOf('captions')>=0}catch(e){}
 if(on){try{player.setOption('captions','track',{})}catch(e){}try{player.unloadModule('captions')}catch(e){}}}
/* Captions (owner 25-12): a language code shows the video's captions in that
   language - its own track when it has one, else YouTube's translation of
   the first track; empty turns them off. */
function captions(lang){
 if(!lang){try{player.setOption('captions','track',{})}catch(e){}try{player.unloadModule('captions')}catch(e){}send({t:'cc',lang:''});return}
 try{player.loadModule('captions')}catch(e){}
 var tries=0;(function pick(){if(want!==lang)return;var list=[];try{list=player.getOption('captions','tracklist')||[]}catch(e){}
  if(!list.length&&tries++<12){setTimeout(pick,350);return}
  var own=null;for(var i=0;i<list.length;i++){if(list[i].languageCode===lang){own=list[i];break}}
  try{if(own)player.setOption('captions','track',{languageCode:lang});
   else if(list.length)player.setOption('captions','track',{languageCode:list[0].languageCode,translationLanguage:{languageCode:lang,languageName:lang}});
   player.setOption('captions','fontSize',1)}catch(e){}
  send({t:'cc',lang:list.length?lang:'',none:!list.length,own:!!own})})()}
var t=document.createElement('script');t.src='https://www.youtube.com/iframe_api';
t.onerror=function(){send({t:'error',code:-1})};document.head.appendChild(t);
</script></body></html>"""


# The page may run its own few lines and YouTube's player, nothing else.
PLAYER_CSP = ("default-src 'none'; script-src 'unsafe-inline' https://www.youtube.com https://s.ytimg.com; "
              "frame-src https://www.youtube-nocookie.com https://www.youtube.com; style-src 'unsafe-inline'; "
              "img-src https://i.ytimg.com data:; base-uri 'none'; form-action 'none'")


@router.get("/tutorials/player", response_class=HTMLResponse, include_in_schema=False)
async def player():
    """Static: the same bytes for everyone, cached by the apps for a day."""
    return HTMLResponse(PLAYER, headers={"Cache-Control": "public, max-age=86400", "Content-Security-Policy": PLAYER_CSP})
