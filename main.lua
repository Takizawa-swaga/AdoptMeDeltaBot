local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
local GUI_NAME = "TakizawaAdoptMeGUI"
local TradeBackend = {}
local TradeConfig = {MaxNodes=4000, ItemImages={}, AmbiguityMargin=0.06, MinConfidence=0.8}
local ITEMS = {{name="Hooray"}, {name="Pupcicle"}, {name="Ribbon Seal"}, {name="Ride Potion"}, {name="Fly Potion"}}
local state = {give=ITEMS[1], want=ITEMS[2], giveQuantity=1, wantQuantity=1, repeatTrades=true, generation=0, running=false}
local alive = true
local stats = {success=0}
local function incrementSuccess() stats.success += 1 end
local function make(class,parent,props)
    local o=Instance.new(class)
    for k,v in pairs(props) do o[k]=v end
    o.Parent=parent
    return o
end
for _,parent in ipairs({pg,game:GetService("CoreGui")}) do
    pcall(function()
        local old=parent:FindFirstChild(GUI_NAME)
        if old then old:Destroy() end
    end)
end
local gui=make("ScreenGui",pg,{Name=GUI_NAME,ResetOnSpawn=false,DisplayOrder=100,IgnoreGuiInset=true})
local window=make("Frame",gui,{Name="Trade",Position=UDim2.fromOffset(6,6),Size=UDim2.fromOffset(284,220),BackgroundColor3=Color3.fromRGB(33,23,33),Active=true})
local scale=make("UIScale",window,{Scale=1})
local function resize()
    local v=workspace.CurrentCamera.ViewportSize
    scale.Scale=math.min(1,(v.X-12)/284,(v.Y-12)/220)
end
local function control(class,name,value,x,y,w,h)
    return make(class,window,{Name=name,Text=value,Position=UDim2.fromOffset(x,y),Size=UDim2.fromOffset(w,h),
        BackgroundColor3=Color3.fromRGB(65,40,59),TextColor3=Color3.fromRGB(255,236,245),TextSize=14,TextWrapped=true,BorderSizePixel=0})
end
control("TextLabel","Title","Трейд",6,4,272,24)
local function selector(side,title,x)
    local i=side=="give" and 1 or 2
    local pick=control("TextButton",side,title.." "..ITEMS[i].name,x,34,133,36)
    pick.Activated:Connect(function()
        if state.running then return end
        i=i%#ITEMS+1; state[side]=ITEMS[i]; pick.Text=title.." "..ITEMS[i].name
    end)
    local key=side.."Quantity"
    local count=control("TextLabel",key,"1",x+44,74,45,26)
    for _,step in ipairs({-1,1}) do
        local b=control("TextButton",key..step,step<0 and "−" or "+",x+(step<0 and 0 or 93),74,40,26)
        b.Activated:Connect(function()
            if state.running then return end
            state[key]=math.clamp(state[key]+step,1,9); count.Text=tostring(state[key])
        end)
    end
end
selector("give","Отдаю",6); selector("want","Получаю",145)
local start=control("TextButton","Start","START",6,106,133,31)
local stop=control("TextButton","Stop","STOP",145,106,133,31)
local status=control("TextLabel","Status","Готов",6,142,272,72)
local function setStatus(message) status.Text=message end
local function addLog(_,message) print("[Трейд] "..message) end
local function setRunning(on)
    if state.running==on then return end
    state.running=on; state.generation+=1
    if on then setStatus("Ищу Trading Hub"); TradeBackend.startTradeBot()
    else TradeBackend.stopTradeBot(); setStatus("Остановлен") end
end
start.Activated:Connect(function() setRunning(true) end)
stop.Activated:Connect(function() setRunning(false) end)
resize()
local resized=workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(resize)
gui.Destroying:Connect(function() alive=false; state.running=false; resized:Disconnect(); TradeBackend.cleanupTradeBot() end)


-- BEGIN TRADE BACKEND: client GUI only; no remotes or connection firing.
do
    local B = TradeBackend
    local function norm(value)
        return tostring(value or ""):gsub("<[^>]*>", ""):gsub("(%l)(%u)", "%1 %2"):gsub("_", " "):lower():gsub("%s+", " "):match("^%s*(.-)%s*$")
    end
    B.normalize = norm
    local function read(o, key)
        local ok, value = pcall(function() return o[key] end)
        if ok then return value end
    end
    local function attr(o, key)
        local ok, value = pcall(function() return o:GetAttribute(key) end)
        if ok then return value end
    end
    local function is(o, class)
        return o and o:IsA(class)
    end
    local function within(o, ancestor)
        while o do if o == ancestor then return true end; o = o.Parent end
        return false
    end
    local function isOwnGui(o)
        while o do
            if o == gui or o.Name == GUI_NAME then return true end
            o = o.Parent
        end
        return false
    end
    local function enabledTree(o)
        while o do
            if isOwnGui(o) then return false end
            if is(o, "GuiObject") and not o.Visible then return false end
            if is(o, "ScreenGui") and read(o, "Enabled") == false then return false end
            o = o.Parent
        end
        return true
    end
    local function path(o)
        local parts = {}
        while o do table.insert(parts, 1, o.Name); o = o.Parent end
        return table.concat(parts, ".")
    end
    local function shown(o)
        if not o or not o.Parent then return false end
        local node = o
        while node do
            if isOwnGui(node) then return false end
            if is(node, "GuiObject") and not node.Visible then return false end
            if is(node, "ScreenGui") and read(node, "Enabled") == false then return false end
            node = node.Parent
        end
        if is(o, "GuiObject") then
            local size = o.AbsoluteSize
            return size.X > 0 and size.Y > 0
        end
        return true
    end
    local function walk(root, visibleOnly)
        local out, stack = {}, {root}
        while #stack > 0 and #out < TradeConfig.MaxNodes do
            local o = table.remove(stack)
            if not isOwnGui(o) then
                if not visibleOnly or enabledTree(o) then
                    table.insert(out, o)
                    for _, child in ipairs(o:GetChildren()) do table.insert(stack, child) end
                end
            end
        end
        return out, #stack > 0
    end
    local function words(o)
        local texts = {norm(o.Name)}
        if is(o, "TextLabel") or is(o, "TextButton") or is(o, "TextBox") then table.insert(texts, norm(o.Text)) end
        for _, child in ipairs(o:GetChildren()) do
            if shown(child) and (is(child, "TextLabel") or is(child, "TextButton")) then table.insert(texts, norm(child.Text)) end
        end
        return texts
    end
    local function exact(o, choices)
        for _, value in ipairs(words(o)) do
            for _, choice in ipairs(choices) do
                if value == choice or value:gsub("%s", "") == choice:gsub("%s", "") then return true end
            end
        end
        return false
    end
    local function button(o)
        return is(o, "TextButton") or is(o, "ImageButton")
    end
    local function resolve(root, choices, predicate)
        local candidates = {}
        local nodes, truncated = walk(root, true)
        if truncated then return nil, "action scan budget exceeded" end
        for _, o in ipairs(nodes) do
            if button(o) and (not predicate or predicate(o)) and exact(o, choices) then
                local explicit = is(o, "TextButton") and norm(o.Text) ~= "" and exact({
                    Name = "", Text = o.Text, IsA = function(_, c) return c == "TextButton" end,
                    GetChildren = function() return {} end,
                }, choices)
                table.insert(candidates, {instance = o, score = explicit and 0.96 or 0.84,
                    reasons = {explicit and "exact visible action text" or "exact action name + verified context"}})
            end
        end
        table.sort(candidates, function(a, b) return a.score > b.score end)
        if #candidates == 0 then return nil, "target missing" end
        if #candidates > 1 and candidates[1].score - candidates[2].score < TradeConfig.AmbiguityMargin then
            return nil, "ambiguous action: " .. #candidates .. " candidates"
        end
        return candidates[1]
    end
    B.resolve = resolve
    local function roles(root, dialog)
        local first, second = {}, {}
        local left = dialog and {"you give", "your offer", "give items"} or {"you", "wants", "wanted", "looking for", "requested items"}
        local right = dialog and {"they give", "you receive", "their offer"} or {"them", "offers", "offered", "offered items", "giving"}
        for _, o in ipairs(walk(root, true)) do
            if is(o, "Frame") or is(o, "ScrollingFrame") then
                local a, b = exact(o, left), exact(o, right)
                if a and not b then table.insert(first, o) elseif b and not a then table.insert(second, o) end
            end
        end
        -- Nested copies of the same side are okay; choose the highest side root.
        local function top(list)
            local out = {}
            for _, o in ipairs(list) do
                local nested = false
                for _, other in ipairs(list) do if o ~= other and within(o, other) then nested = true end end
                if not nested then table.insert(out, o) end
            end
            return #out == 1 and out[1] or nil
        end
        return top(first), top(second)
    end
    B.findSides = roles
    local function catalog()
        local names = {}
        for _, item in ipairs(ITEMS) do names[norm(item.name)] = item.name end
        if state.give then names[norm(state.give.name)] = state.give.name end
        if state.want then names[norm(state.want.name)] = state.want.name end
        return names
    end
    local function itemName(o)
        local names = catalog()
        for _, key in ipairs({"ItemName", "DisplayName", "PetName"}) do
            local value = attr(o, key)
            if value and names[norm(value)] then return names[norm(value)], 0.98 end
        end
        for _, value in ipairs(words(o)) do
            local stripped = value:gsub("%s+[x×]%s*%d+$", ""):gsub("^%d+%s*[x×]%s*", "")
            if names[stripped] then return names[stripped], 0.94 end
        end
        return nil
    end
    local function quantity(o)
        for _, key in ipairs({"Quantity", "Count", "Amount"}) do
            local n = tonumber(attr(o, key))
            if n and n >= 1 and n % 1 == 0 then return n end
        end
        for _, value in ipairs(words(o)) do
            local n = tonumber(value:match("[x×]%s*(%d+)$") or value:match("^(%d+)%s*[x×]"))
            if n then return n end
        end
        for _, child in ipairs(o:GetChildren()) do
            if shown(child) and exact(child, {"quantity", "count", "amount"}) then
                local n = tonumber(read(child, "Text"))
                if n and n >= 1 then return n end
            end
        end
        return nil -- never assume that an icon means quantity one
    end
    local function images(o)
        local out = {}
        for _, child in ipairs(walk(o, true)) do
            if is(child, "ImageLabel") or is(child, "ImageButton") then
                local uri = read(child, "Image")
                if uri and uri ~= "" then table.insert(out, uri) end
            end
        end
        return out
    end
    function B.imageKey(o)
        local uri = read(o, "Image") or ""
        local size, offset = read(o, "ImageRectSize"), read(o, "ImageRectOffset")
        if size and (size.X ~= 0 or size.Y ~= 0) then
            return uri .. "|offset=" .. tostring(offset and offset.X or 0) .. "," .. tostring(offset and offset.Y or 0)
                .. "|size=" .. tostring(size.X) .. "," .. tostring(size.Y)
        end
        return uri
    end
    function B.parseItems(root)
        local result, seen = {}, {}
        if not root then return result end
        local nodes, truncated = walk(root, true)
        if truncated then return {{root = root, unknown = true, confidence = 0}} end
        for _, o in ipairs(nodes) do
            if is(o, "GuiObject") then
                local name, confidence
                if o ~= root then name, confidence = itemName(o) end
                if exact(o, {"you", "them", "you give", "they give", "wants", "wanted", "offers", "offered", "inventory", "backpack"}) then name = nil end
                local tile = o
                if name and (is(o, "TextLabel") or is(o, "ImageLabel")) and is(o.Parent, "GuiObject") then tile = o.Parent end
                if not name and (is(o, "ImageLabel") or is(o, "ImageButton")) then
                    name = TradeConfig.ItemImages[B.imageKey(o)]
                    if name then confidence = 0.92 end
                end
                if name and not seen[tile] then
                    seen[tile] = true
                    local icons = images(tile)
                    local n = quantity(tile)
                    local action = button(tile) and tile or nil
                    if not action then
                        for _, child in ipairs(walk(tile, true)) do
                            if button(child) and not exact(child, {"remove", "delete", "close", "x", "+", "add"}) then
                                if action then action = nil; break end
                                action = child
                            end
                        end
                    end
                    table.insert(result, {root = tile, name = name, quantity = n, image = icons[1],
                        images = icons, confidence = n and confidence or 0.60, unknown = n == nil, action = action})
                elseif not name and (is(o, "ImageLabel") or is(o, "ImageButton")) and read(o, "Image") ~= ""
                    and (norm(o.Name):find("item", 1, true) or norm(o.Name):find("pet", 1, true) or norm(o.Parent.Name):find("slot", 1, true))
                    and not exact(o, {"add", "add item", "plus", "remove", "close"}) then
                    -- Preserve uninterpreted icon evidence for diagnostics, not matching.
                    table.insert(result, {root = o, name = nil, quantity = quantity(o), image = read(o, "Image"), unknown = true, confidence = 0})
                end
            end
        end
        -- Do not count nested label/icon representations twice.
        local out = {}
        for _, entry in ipairs(result) do
            local nested = false
            for _, other in ipairs(result) do
                if entry ~= other and other.name and within(entry.root, other.root) and entry.root ~= other.root then nested = true end
            end
            if not nested then table.insert(out, entry) end
        end
        return out
    end
    local function total(items, expected)
        local count, confidence = 0, 1
        for _, entry in ipairs(items) do
            if entry.unknown or not entry.name or not entry.quantity then return nil, 0, "unknown item/quantity" end
            if norm(entry.name) ~= norm(expected) then return nil, 0, "different/additional item" end
            count += entry.quantity; confidence = math.min(confidence, entry.confidence)
        end
        return count, confidence
    end
    local reason
    local pending, input
    local function caption(o)
        if is(o,"TextButton") or is(o,"TextLabel") then return norm(o.Text):gsub("[%.вЂ¦]+$","") end
        return ""
    end
    local function action(root, label)
        local hit = resolve(root,{norm(label)})
        if not hit then
            local nodes,truncated=walk(root,true)
            if not truncated then
                for _,o in ipairs(nodes) do
                    if shown(o) and caption(o)==norm(label) then
                        local parent=o.Parent
                        while parent and within(parent,root) and not button(parent) do parent=parent.Parent end
                        if parent and within(parent,root) then
                            if hit and hit.instance~=parent then return nil end
                            hit={instance=parent}
                        end
                    end
                end
            end
        end
        if not hit then reason="Не найдена однозначная кнопка: "..label end
        return hit and hit.instance
    end
    local function panel(root, title)
        local found
        for _,o in ipairs(walk(root,true)) do
            if shown(o) and caption(o)==title and not button(o) then
                local box=o.Parent
                while box and box~=root and #walk(box,true)<3 do box=box.Parent end
                if found and found~=box then return nil end
                found=box
            end
        end
        return found
    end
    local function amount(root,name)
        if not root then return nil end
        local items=B.parseItems(root)
        local n=total(items,name)
        -- An extra anonymous icon cannot be silently dropped by the item parser.
        for _,o in ipairs(walk(root,true)) do
            if (is(o,"ImageLabel") or is(o,"ImageButton")) and read(o,"Image")~="" and not exact(o,{"+","add item"}) then
                local identified=false
                for _,entry in ipairs(items) do
                    if entry.name and within(o,entry.root) then identified=true end
                end
                if not identified then return nil end
            end
        end
        return n
    end
    local function click(pg,o)
        if not o or not shown(o) or not button(o) or o.Active==false or read(o,"Interactable")==false then return false end
        local p=o.AbsolutePosition+o.AbsoluteSize/2
        local hits=pg:GetGuiObjectsAtPosition(p.X,p.Y)
        if not hits[1] or not within(hits[1],o) then reason="Кнопка перекрыта: "..o.Name; return false end
        input=input or UIS:CreateVirtualInput()
        if not input then reason="Roblox не предоставил VirtualInput"; return false end
        input:SendMouseButton(p,Enum.UserInputType.MouseButton1,true,0)
        input:SendMouseButton(p,Enum.UserInputType.MouseButton1,false,0)
        return true
    end
    function B.stopTradeBot()
        if pending then task.cancel(pending); pending=nil end
    end
    B.cleanupTradeBot=B.stopTradeBot
    function B.startTradeBot()
        local pg=Players.LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return false end
        local generation=state.generation
        local give,want=state.give.name,state.want.name
        local g,w=state.giveQuantity,state.wantQuantity
        local phase,last="HOME",nil
        local pick,previous
        local function matched(box,left,right)
            return amount(panel(box,left),give)==g and amount(panel(box,right),want)==w
        end
        local function go(target,nextPhase)
            if (state.mode=="Dry Run" or state.mode=="Manual") and (nextPhase=="POSTED" or nextPhase=="FINAL" or nextPhase=="RECEIPT") then return end
            if click(pg,target) then phase=nextPhase end
        end
        local function step()
            if phase=="HOME" then
                local view=action(pg,"view my listings")
                if view then
                    local empty=false
                    for _,o in ipairs(walk(view.Parent,true)) do
                        if caption(o):match("^0%s*/%s*%d+ listings$") then empty=true end
                    end
                    if empty then go(action(pg,"post a listing"),"FORM") else go(view,"CHECK") end
                elseif panel(pg,"post listing") then phase="FORM"
                elseif panel(pg,"my listings") then phase="CHECK"
                else go(action(pg,"trading hub phone"),"HOME") end
            elseif phase=="CHECK" then
                local box=panel(pg,"my listings")
                if box and matched(box,"you","them") then go(action(box,"offers"),"OFFERS")
                elseif box then
                    local page,count
                    for _,o in ipairs(walk(box,true)) do
                        local a,b=caption(o):match("^listing%s+(%d+)/(%d+)$")
                        if a then page,count=tonumber(a),tonumber(b) end
                    end
                    if page and page<count then go(action(box,"next"),"CHECK")
                    elseif page and page==count then go(action(box,"back"),"NEW") end
                end
            elseif phase=="NEW" then go(action(pg,"post a listing"),"FORM")
            elseif phase=="FORM" then
                local box=panel(pg,"post listing")
                if not box then return end
                local left,right=panel(box,"you"),panel(box,"them")
                local a,b=amount(left,give),amount(right,want)
                if not a or not b then return end
                if a==g and b==w then go(action(box,"post listing"),"FEE")
                elseif a<g then pick=give; previous=a; go(action(left,"+"),"PICK")
                elseif b<w then pick=want; previous=b; go(action(right,"+"),"PICK") end
            elseif phase=="PICK" then
                local box=panel(pg,"backpack") or panel(pg,"journal") or panel(pg,"rarity")
                if box then
                    local tile=action(box,pick)
                    if tile then go(tile,"ADD") else
                        local pets=action(box,"pets")
                        if pets then click(pg,pets) end
                        for _,o in ipairs(walk(box,true)) do
                            if is(o,"TextBox") and shown(o) and o.Text~=pick and o.Text=="" then
                                o:CaptureFocus()
                                if UIS:GetFocusedTextBox()==o then
                                    input=input or UIS:CreateVirtualInput()
                                    if input then input:SendTextInput(pick) end
                                    o:ReleaseFocus()
                                end
                            end
                        end
                    end
                end
            elseif phase=="ADD" then
                local box=panel(pg,"add item")
                if box then go(action(box,"add"),"VERIFY ADD") else phase="VERIFY ADD" end
            elseif phase=="VERIFY ADD" then
                local box=panel(pg,"post listing")
                if box and amount(panel(box,pick==give and "you" or "them"),pick)==previous+1 then phase="FORM" end
            elseif phase=="FEE" then
                local box=panel(pg,"want to post this listing for 100 bucks?")
                if box then go(action(box,"yes"),"POSTED") end
            elseif phase=="POSTED" then
                local box=panel(pg,"my listings")
                if box and matched(box,"you","them") then go(action(box,"offers"),"OFFERS")
                elseif action(pg,"view my listings") then go(action(pg,"view my listings"),"POSTED") end
            elseif phase=="OFFERS" then
                local box=panel(pg,"offers")
                if not box then return end
                for _,o in ipairs(walk(box,true)) do
                    if button(o) and exact(o,{"accept"}) then
                        local row=o.Parent
                        while row and within(row,box) and action(row,"accept")==o do
                            if action(row,"decline") and matched(row,"you","them") then go(o,"REVIEW"); return end
                            row=row.Parent
                        end
                    end
                end
            elseif phase=="REVIEW" then
                local box=panel(pg,"confirm trade")
                if box and matched(box,"you give","you gain") then go(action(box,"confirm trade"),"FINAL") end
            elseif phase=="FINAL" then
                local box=panel(pg,"confirm trade")
                if box and matched(box,"you give","you gain") and panel(box,"this cannot be undone. complete trade?") then
                    go(action(box,"accept"),"RECEIPT")
                end
                if panel(pg,"trade receipt") then phase="RECEIPT" end
            elseif phase=="RECEIPT" then
                local box=panel(pg,"trade receipt")
                if box and amount(box,want)==w then
                    if click(pg,action(box,"thanks!")) then
                        incrementSuccess()
                        if state.repeatTrades then phase="AFTER" else setRunning(false) end
                    end
                end
            elseif phase=="AFTER" then
                if action(pg,"post a listing") then go(action(pg,"post a listing"),"FORM")
                else local box=panel(pg,"my listings"); if box then go(action(box,"back"),"AFTER") end end
            end
        end
        local function poll()
            pending=nil
            if generation~=state.generation or not alive or not state.running then return end
            if give~=state.give.name or want~=state.want.name or g~=state.giveQuantity or w~=state.wantQuantity then setRunning(false); return end
            reason=nil
            local ok,err=pcall(step)
            if not state.running then return end
            local status=ok and (phase.." · "..(reason or "Ожидаю изменения экрана")) or tostring(err)
            if status~=last then last=status; setStatus(status); addLog("OWNER",status) end
            pending=task.delay(phase=="OFFERS" and 1 or 0.25,poll)
        end
        pending=task.delay(0,poll)
        return true
    end
end
