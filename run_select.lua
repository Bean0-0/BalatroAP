-- The slot defines the pool. Received items (including starting inventory)
-- and wins determine what can actually be played.
local AP = G.AP
local function active()
    return isAPProfileLoaded() and AP.slot_data and AP.slot_data.included_decks and
        AP.slot_data.included_stakes
end

local function owned(key)
    local profile = G.PROFILES[AP.profile_Id]
    local center = G.P_CENTERS[key]
    return center and center.key == key and profile.backs and profile.backs[key] == true
        and tableContains(AP.slot_data.included_decks, key) or false
end

function AP.sync_deck(center)
    local unlocked = owned(center.key)
    center.unlocked, center.discovered, center.ap_unlocked = unlocked, unlocked, unlocked
    if unlocked then center.hidden, center.wip = false, nil end
end

function AP.default_deck(key)
    if owned(key) then return key end
    for _, candidate in ipairs(AP.slot_data.included_decks) do
        if owned(candidate) then return candidate end
    end
end

local function default_stake(deck, key)
    if not owned(deck) then return end
    local index = AP.stake_index_for_key(key)
    if index and check_stake_unlock(index, deck) then return key end
    for i in ipairs(AP.slot_data.included_stakes) do
        if check_stake_unlock(i, deck) then return AP.stake_key(i) end
    end
end

local function resolve(choices)
    choices.deck_choice = AP.default_deck(choices.deck_choice)
    choices.stake_choice = default_stake(choices.deck_choice, choices.stake_choice)
    return choices.stake_choice ~= nil
end

-- Steamodded converts keys into a deck name and a numeric stake just before
-- starting. Resolve the name first so an old Quick Start cannot override it.
function AP.prepare_run(args)
    local deck = args.deck_choice and args.deck_choice.name
    local back = G.GAME.viewed_back or G.GAME.selected_back
    local key = back and back.effect and back.effect.center.key
    if deck then
        key = nil
        for _, k in ipairs(AP.slot_data.included_decks) do
            if G.P_CENTERS[k] and G.P_CENTERS[k].name == deck then key = k break end
        end
    end
    local last = G.PROFILES[AP.profile_Id].last_choices or {}
    local requested = tonumber(args.stake_choice or args.stake)
    local stake = requested and G.P_CENTER_POOLS.Stake[requested]
    local choice = {
        deck_choice = key or last.deck_choice,
        stake_choice = args.stake_choice and last.stake_choice or (stake and stake.key)
    }
    if not resolve(choice) then
        AP.log("No unlocked Archipelago deck and stake yet")
        return false
    end
    args.deck_choice = {name = G.P_CENTERS[choice.deck_choice].name}
    args.stake = AP.stake_index_for_key(choice.stake_choice)
    args.stake_choice = args.stake
    AP.log("Starting " .. choice.deck_choice .. " on " .. choice.stake_choice)
    return true
end

local select = SMODS.RunSelect
local function current_deck()
    return select and select.Setup.choices.deck_choice or AP.default_deck()
end

if SMODS.stake_is_unlocked then
    local original = SMODS.stake_is_unlocked
    SMODS.stake_is_unlocked = function(key, deck)
        if not active() then return original(key, deck) end
        deck = deck or current_deck()
        local i = AP.stake_index_for_key(key)
        return owned(deck) and i ~= nil and check_stake_unlock(i, deck)
    end
end

local function deck_pool()
    local pool, locked = {}, {}
    for _, key in ipairs(AP.slot_data.included_decks) do
        local center = G.P_CENTERS[key]
        if center and center.key == key then
            AP.sync_deck(center)
            table.insert(center.unlocked and pool or locked, center)
        end
    end
    for _, center in ipairs(locked) do table.insert(pool, center) end
    return pool
end

local function stake_pool()
    local pool = {}
    for i in ipairs(AP.slot_data.included_stakes) do
        pool[#pool + 1] = G.P_STAKES[AP.stake_key(i)]
    end
    return pool
end

local function hook_page(page, pool, default)
    if not page or page.ap_hooked then return end
    page.ap_hooked = true
    local generate, set_default = page.generate_pool, page.set_default
    local handle, random, can_continue = page.handle_choice, page.choose_random, page.can_continue
    function page:generate_pool()
        if active() then return pool() end
        return generate(self)
    end
    function page:set_default(key)
        if active() then return default(key) end
        return set_default(self, key)
    end
    function page:can_continue()
        if active() then
            local choices = select.Setup.choices
            if not default_stake(choices.deck_choice, choices.stake_choice) then return false end
        end
        if can_continue then return can_continue(self) end
        return true
    end
    function page:handle_choice(choice, remove)
        if active() then
            if remove then return end
            local key = self.key == 'deck_choice' and choice.config.center.key or choice
            if not key or default(key) ~= key then return end
            if self.key == 'deck_choice' then
                local choices = select.Setup.choices
                choices.stake_choice = default_stake(key, choices.stake_choice)
            end
        end
        return handle(self, choice, remove)
    end
    function page:choose_random()
        if not active() then return random(self) end
        -- Steamodded retries indefinitely on an empty pool or a repeated roll.
        local options = {}
        for _, item in ipairs(pool()) do
            if item.key ~= select.Setup.choices[self.key] and default(item.key) == item.key then
                options[#options + 1] = item
            end
        end
        if #options == 0 then return end
        local item = options[math.random(#options)]
        self:handle_choice(self.key == 'deck_choice' and {config = {center = item}} or item.key)
    end
end

local function hook_deck_page(page)
    if not page or page.ap_hooked then return end
    hook_page(page, deck_pool, AP.default_deck)
    local create = page.create_selection_card
    function page:create_selection_card(key, number, area)
        local card = create(self, key, number, area)
        local center = card.config.center
        if active() and not center.unlocked then
            -- The base picker uses a generic locked back. Restore the deck art
            -- and use the normal sticker layer on just the top card.
            card.children.back:set_sprite_pos(center.pos)
            if number == select.Internals.stack_size then
                G.shared_stickers.rand_ap_deck_lock = AP.locked_stickers[1]
                card.sticker = 'rand_ap_deck_lock'
            end
        end
        return card
    end
end

local function hook_pages()
    hook_deck_page(select.Pages.deck_choice)
    local page = select.Pages.stake_choice
    if not page or page.ap_hooked then return end
    hook_page(page, stake_pool, function(key) return default_stake(current_deck(), key) end)
    local unlocked = page.is_stake_unlocked
    page.is_stake_unlocked = function(stake)
        if not active() then return unlocked(stake) end
        local i = stake and AP.stake_index_for_key(stake.key)
        local deck = current_deck()
        if not i or not owned(deck) then return false end
        return check_stake_unlock(i, deck), AP.has_deck_win(deck, i)
    end
end

if select and select.Functions then
    hook_pages()
    local functions = select.Functions
    local setup, create, start = G.UIDEF.run_select_galdur, functions.create_page, functions.start_run
    function G.UIDEF.run_select_galdur(...)
        hook_pages()
        return setup(...)
    end
    function functions.create_page(key, ...)
        if key == 'deck_choice' or key == 'stake_choice' then
            local page = select.Pages[key]
            page.pool = page:generate_pool()
            if active() then resolve(select.Setup.choices) end
        end
        return create(key, ...)
    end
    function functions.start_run(quick, skip, ...)
        if active() then
            local last = G.PROFILES[AP.profile_Id].last_choices
            local choices = quick and not skip and last or select.Setup.choices
            if not resolve(choices) then
                attention_text({text = 'Waiting for an Archipelago deck and stake', scale = 0.5, hold = 3})
                return
            end
        end
        return start(quick, skip, ...)
    end
end

-- Rebuild only an open selection page. Multiple item packets can arrive in
-- the same frame, including a deck and its first per-deck stake.
function AP.refresh_run_select()
    if not select or not active() or not G.OVERLAY_MENU or AP.refresh_pending then return end
    local menu = G.OVERLAY_MENU
    if not menu:get_UIE_by_ID('run_select') then return end
    AP.refresh_pending = true
    G.E_MANAGER:add_event(Event({blocking = false, blockable = false, pause_force = true,
        func = function()
            AP.refresh_pending = nil
            if active() and G.OVERLAY_MENU == menu and menu:get_UIE_by_ID('run_select') then
                local page = select.Internals.pages[select.Internals.current_page]
                if page == 'deck_choice' or page == 'stake_choice' then
                    resolve(select.Setup.choices)
                    select.Functions.change_page({UIBox = menu, config = {ref_value = 0}})
                end
            end
            return true
        end}))
end
