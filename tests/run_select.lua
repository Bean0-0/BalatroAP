-- Run from the mod root with luajit tests/run_select.lua /path/to/smods/src
-- Use real Steamodded page handlers and AP item callbacks without a server or game window.
local smods = assert(arg[1], 'Pass the Steamodded src directory') .. '/'
local function noop() end
local function identity(x) return x end
local profile = {backs={},received_indeces={},stake_unlocks={},deck_usage={},deck_stake={},last_choices={}}
G = {AP={profile_Id=4,id_offset=5606000,APAddress='',APPort='1',this_mod={path=''},log=noop,
    stake_unlock_modes={unlocked=0,vanilla=1,linear=2,stake_as_item=3,stake_as_item_per_deck=4},
    StakeQueue={},Spectral={},check_cardarea_debuff=noop},
    SETTINGS={profile=4,tutorial_complete=true}, PROFILES={[4]=profile,[1]={deck_usage={}}},
    FUNCS={AP_unlock_item=noop}, UIDEF={}, P_CENTERS={}, P_STAKES={}, P_CENTER_POOLS={Back={},Stake={}},
    GAME={},C={STAKES={},UI={}}, E_MANAGER={queues={},clear_queue=noop,add_event=function(self,e) e.func() end},
    save_settings=noop}
Game,Card,CardArea={},{},{}
SMODS = {Stake={inject_class=noop},Stakes={},config={},GameObject={}, Atlas=noop, stake_is_unlocked=function() return 'vanilla' end}
function SMODS.GameObject:extend(def)
    return setmetatable(def,{__call=function(_,page)
        setmetatable(page,{__index=def})
        def.obj_table[page.key]=page
        table.insert(def.obj_buffer,page.key)
    end})
end
HEX,copy_table,Event,play_sound=identity,identity,identity,noop
notify_alert=noop
get_deck_win_sticker=noop
NFS={load=loadfile}
AP=function() return setmetatable({},{__index=function() return noop end}) end
function isAPProfileLoaded() return G.SETTINGS.profile==4 end
dofile(smods..'utils/run_select.lua')
dofile(smods..'game_objects/runselectpage.lua')
dofile('ap_connection.lua')
dofile('stake.lua')
dofile('run_select.lua')
local function fragment(path, first, after)
    local file=assert(io.open(path))
    local src=file:read('*a'):gsub('\r\n','\n')
    file:close()
    local i=assert(src:find(first,1,true))
    local j=assert(src:find(after,i+1,true))
    assert(loadstring(src:sub(i,j-1),first))()
end
fragment('randomizer.lua','function G.AP.check_progress()', 'local check_for_unlockRef')
local slot={included_decks={},included_stakes={2},stake_unlock_mode=1,required_stake=2}
G.AP.slot_data=slot
for i=1,15 do
    local key=G.APItems[5606000+i]
    slot.included_decks[i]=key
    profile.deck_stake[key]={}
    G.P_CENTERS[key]={name=key,key=key,order=i,set='Back',unlocked=i==1,pos={x=i,y=2}}
    G.P_CENTER_POOLS.Back[i]=G.P_CENTERS[key]
end
local rs=SMODS.RunSelect
local dp,sp=rs.Pages.deck_choice,rs.Pages.stake_choice
local ch=rs.Setup.choices
rs.Internals.pages={'deck_choice','stake_choice'}
local function choose(deck) dp:handle_choice({config={center=G.P_CENTERS[deck]}}) end
local function defaults()
    ch.deck_choice=dp:set_default(profile.last_choices.deck_choice)
    ch.stake_choice=sp:set_default(profile.last_choices.stake_choice)
end
local started
G.FUNCS.start_run=function(_,args)
    init_AP_stakes()
    assert(G.AP.prepare_run(args))
    started=args
end
local function receive(index,id) on_items_received({{index=index,item=5606000+id}}) end
APConnect()
receive(0,8)
receive(1,2)
G.AP.goal=5
G.AP.server_load=noop
G.AP.locked_stickers={}
G.AP.UnlockConsCache={}
G.AP.this_mod.config={modded=1}
G.localization={descriptions={Back={}}}
G.CHALLENGES={}
SMODS.Stickers={rand_ap_borrowed={}}
G.FUNCS.initialize_shop_items=noop
Game.init_item_prototypes=noop
profile.MEMORY={}
local original={key='stake_red',name='Red Stake',order=2,stake_level=2,unlocked=false}
SMODS.Stakes.stake_red=original
G.P_STAKES.stake_red=original
fragment('randomizer.lua','local game_init_item_prototypesRef', '-- handle shop cards')
Game.init_item_prototypes(G)
assert(G.AP.GameObjectInit and profile.received_indeces[0] and profile.received_indeces[1])
assert(G.P_CENTERS.b_red.key=='b_red' and not G.P_CENTERS.b_red.unlocked)
assert(original.order==2 and G.P_STAKES.stake_red.order==1)
assert(profile.MEMORY.deck=='b_blue')
print('PASS initial profile sync and isolation of Steamodded stake definitions')
profile.last_choices={deck_choice='b_red',stake_choice='stake_white'}
defaults()
local pool=dp:generate_pool()
assert(#pool==15 and pool[1].unlocked and pool[2].unlocked)
for i=3,15 do assert(not pool[i].unlocked) end
assert(ch.deck_choice=='b_blue' and ch.stake_choice=='stake_red')
assert(#sp:generate_pool()==1 and sp:generate_pool()[1].key=='stake_red')
assert(not SMODS.stake_is_unlocked('stake_white','b_blue'))
assert(not SMODS.stake_is_unlocked('stake_red','b_red'))
-- Exercise actual page population and the AP emplace filter, not just the pool.
local function check_picker_cards()
    local function sprite(x,y,w,h,atlas,pos)
        return {states={collide={}}, remove=noop, set_role=noop, sprite_pos=pos,
            set_sprite_pos=function(self,p) self.sprite_pos=p end}
    end
    G.shared_stickers={}
    G.AP.locked_stickers[1]={role={},draw_shader=noop}
    SMODS.create_sprite=sprite
    setmetatable(Card,{__call=function(_,x,y,w,h,_,center,params)
        return {T={x=x,y=y,w=w,h=h},params=params or {},states={},config={center=center},
            children={back=sprite()},remove=noop}
    end})
    function CardArea:emplace(card)
        if self.config.type=='deck' then table.insert(self.cards,1,card)
        else table.insert(self.cards,card) end
    end
    function CardArea:remove_card(card) assert(table.remove(self.cards)==card) end
    setmetatable(CardArea,{__call=function(_,x,y,w,h,config)
        return setmetatable({T={x=x,y=y},config=config,cards={}},{__index=CardArea})
    end})
    G.AP.update_ap_debuff=noop
    fragment('randomizer.lua','local cardArea_emplaceRef', '-- AreJokersRemoved + AreConsumablesRemoved')
    G.ROOM,G.I,G.sticker_map={T={w=10,h=10,y=0}},{CARDAREA={}},{stake_red='red'}
    dp.pool,dp.amount=pool,10
    for page=1,2 do
        rs.Functions.build_selection_areas('deck_choice')
        rs.Functions.populate_selection_ui('deck_choice',page)
        for i,area in ipairs(rs.Internals.select_areas) do
            local index=(page-1)*dp.amount+i
            local expected=pool[index]
            assert(#area.cards==(expected and dp.stack_size or 0), 'Missing deck in slot '..index)
            if expected then
                for j,card in ipairs(area.cards) do
                    assert(card.config.center==expected and not card.bypass_lock)
                    assert(card.config.center.unlocked==(index<=2))
                    assert(card.children.back.sprite_pos==expected.pos, 'Missing artwork for '..expected.key)
                    if index>2 and j==1 then
                        assert(card.sticker and G.shared_stickers[card.sticker]==G.AP.locked_stickers[1])
                        dp:handle_choice(card)
                        assert(ch.deck_choice=='b_blue')
                    else
                        assert(not card.sticker)
                    end
                end
            end
        end
    end
    sp.pool,sp.amount=sp:generate_pool(),1
    rs.Functions.build_selection_areas('stake_choice')
    rs.Functions.populate_selection_ui('stake_choice',1)
    local chip=assert(rs.Internals.select_areas[1].cards[1], 'Missing Red Stake chip')
    assert(chip.params.stake=='stake_red' and not chip.params.stake_chip_locked)
    local tower=CardArea(0,0,1,1,{run_select_stake_tower=true})
    tower:emplace(chip)
    assert(tower.cards[1]==chip)
    local shop=CardArea(0,0,1,1,{type='shop'})
    shop:emplace(Card(0,0,1,1,nil,G.P_CENTERS.b_red))
    assert(#shop.cards==0, 'Locked gameplay card escaped the AP filter')
    rs.Internals.select_areas={}
    print('PASS both deck pages, Red Stake chip, tower and gameplay filter')
end
check_picker_cards()
choose('b_red')
assert(ch.deck_choice=='b_blue')
rs.Functions.start_run(true)
assert(started.deck_choice.name=='b_blue' and started.stake_choice==1 and G.P_CENTER_POOLS.Stake[1].stake_level==2)
choose('b_ghost')
rs.Functions.start_run()
assert(started.deck_choice.name=='b_ghost' and started.stake_choice==1)
dp:choose_random()
assert(ch.deck_choice=='b_blue')
sp:choose_random()
assert(ch.stake_choice=='stake_red')
print('PASS 15 decks, Ghost + Blue received, 13 locked, only Red Stake, stale Quick Start, Play, Random')
local refresh=0
G.OVERLAY_MENU={get_UIE_by_ID=function() return true end}
rs.Functions.change_page=function(ui)
    assert(rs.Functions.get_page_key(ui.config.ref_value)==1)
    refresh=refresh+1
    dp.pool=dp:generate_pool()
end
receive(2,3)
receive(2,3)
assert(refresh==1 and G.P_CENTERS.b_yellow.unlocked and dp.pool[2].key=='b_yellow')
rs.Internals.stack_size=dp.stack_size
local yellow=dp:create_selection_card('b_yellow',dp.stack_size,{T={x=0,y=0}})
assert(yellow.children.back.sprite_pos==G.P_CENTERS.b_yellow.pos and not yellow.sticker)
print('PASS deck artwork, locked selection, and padlock removed on receipt')
G.OVERLAY_MENU=nil
G.AP.goal=5
for i=1,7 do profile.deck_usage[slot.included_decks[i]]={wins={[1]=2,[2]=1}} end
profile.deck_usage.b_challenge={wins={1}}
assert(G.AP.check_progress()==7)
G.sticker_map={stake_red='red'}
assert(get_deck_win_sticker(G.P_CENTERS.b_blue)=='red')
fragment('randomizer.lua','function sendLocationCleared(id)','-- gets called after connection')
AP={State={SLOT_CONNECTED=5}}
G.APClient.get_state=function() return 5 end
G.APClient.missing_locations={123}
G.AP.location_id_to_item_name={}
G.FUNCS.resolve_location_id_to_name=noop
local sent=0
G.APClient.LocationChecks=function(_,locations) assert(locations[1]==123) sent=sent+1 end
sendLocationCleared(123)
sendLocationCleared(124)
assert(sent==1)
print('PASS win sticker and only missing checks submitted')
print('PASS live unlock, duplicate delivery, unique goal excludes out-of-slot wins and repeat wins')
slot.included_decks={'b_blue','b_ghost'}
slot.included_stakes={2,5,8}
profile.deck_usage={b_blue={wins={1}},b_ghost={wins={0}}}
init_AP_stakes()
assert(#dp:generate_pool()==2)
for _,mode in ipairs({1,2}) do
    slot.stake_unlock_mode=mode
    assert(SMODS.stake_is_unlocked('stake_blue','b_blue'))
    assert(not SMODS.stake_is_unlocked('stake_gold','b_blue'))
    assert(not SMODS.stake_is_unlocked('stake_blue','b_ghost'))
    ch.deck_choice,ch.stake_choice='b_blue','stake_blue'
    choose('b_ghost')
    assert(ch.stake_choice=='stake_red')
end
slot.stake_unlock_mode=0
assert(SMODS.stake_is_unlocked('stake_gold','b_ghost'))
slot.stake_unlock_mode=3
receive(3,394)
init_AP_stakes()
assert(not SMODS.stake_is_unlocked('stake_red','b_ghost'))
assert(sp:set_default('stake_red')=='stake_blue')
assert(G.P_CENTER_POOLS.Stake[2].unlocked)
slot.stake_unlock_mode=4
receive(4,457)
receive(5,415)
assert(sp:set_default(nil)=='stake_red')
choose('b_blue')
assert(ch.stake_choice=='stake_gold')
assert(not SMODS.stake_is_unlocked('stake_red','b_blue'))
print('PASS all five unlock modes, per-deck switching, reordered stake items, excluded decks')
profile.backs={}
local warned
attention_text=function() warned=true end
defaults()
dp:choose_random()
sp:choose_random()
rs.Functions.start_run()
assert(warned and not dp:can_continue())
G.SETTINGS.profile=1
assert(SMODS.stake_is_unlocked('stake_red','b_blue')=='vanilla')
assert(dp:generate_pool()==G.P_CENTER_POOLS.Back)
assert(dp:set_default(nil)=='b_red' and sp:set_default(nil)=='stake_white')
local normal=dp:create_selection_card('b_red',dp.stack_size,{T={x=0,y=0}})
assert(not normal.sticker and normal.children.back.sprite_pos~=G.P_CENTERS.b_red.pos)
print('PASS empty inventory blocked and normal profile defaults restored')
