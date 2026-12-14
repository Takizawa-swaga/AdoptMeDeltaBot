local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
local GUI_NAME = "TakizawaAdoptMeGUI"
local TradeBackend = {}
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
control("TextLabel","Title","Трейд · v2",6,4,272,24)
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


-- Owner-side controller. IDs are learned only from labelled inventory tiles.
local function normal(value)
    return tostring(value or ""):lower():gsub("<[^>]*>",""):gsub("…",""):gsub("%.+$",""):gsub("%s+"," "):match("^%s*(.-)%s*$")
end
local function visible(o)
    local node=o
    while node and node~=pg do
        if node==gui or (node:IsA("GuiObject") and not node.Visible) or (node:IsA("ScreenGui") and node.Enabled==false) then return false end
        node=node.Parent
    end
    return node==pg
end
local function inside(o,parent)
    while o do if o==parent then return true end; o=o.Parent end
    return false
end
local function button(o) return o:IsA("TextButton") or o:IsA("ImageButton") end
local function caption(o)
    return (o:IsA("TextLabel") or o:IsA("TextButton")) and normal(o.Text) or ""
end
local function snapshot()
    local list,stack={},{pg}
    while #stack>0 do
        local o=table.remove(stack)
        if o~=gui and visible(o) then
            table.insert(list,o)
            for _,child in ipairs(o:GetChildren()) do table.insert(stack,child) end
        end
    end
    return list
end
local nodes,reason
local function find(root,label,asButton)
    if not root then return nil end
    label=normal(label)
    local found
    for _,o in ipairs(nodes) do
        if inside(o,root) and (caption(o)==label or asButton and button(o) and normal(o.Name)==label) then
            local target=o
            if asButton then
                while target and inside(target,root) and not button(target) do target=target.Parent end
                if not target or not inside(target,root) then target=nil end
            elseif not o:IsA("TextLabel") then target=nil end
            if target then
                if found and found~=target then return nil end
                found=target
            end
        end
    end
    return found
end
local function screen(label)
    local heading=find(pg,label,false)
    if not heading then return nil end
    local parent=heading.Parent
    while parent and parent~=pg and #parent:GetChildren()==1 do parent=parent.Parent end
    return parent
end
local known={}
for _,item in ipairs(ITEMS) do known[normal(item.name)]=item.name end
local learned={}
local function identity(o)
    local label=known[normal(o:GetAttribute("ItemName") or o:GetAttribute("PetName") or o:GetAttribute("DisplayName"))] or known[caption(o)]
    local id=o:GetAttribute("ItemId") or o:GetAttribute("PetId")
    local key=id and (typeof(id).."/"..tostring(id))
    return label,key
end
local function learn(box)
    for _,o in ipairs(nodes) do
        if inside(o,box) then
            local name,key=identity(o)
            if name and key then
                if learned[key]==nil then learned[key]=name elseif learned[key]~=name then learned[key]=false end
            end
        end
    end
end
local function amount(root,name)
    if not root then return nil end
    local sum=0
    for _,o in ipairs(nodes) do
        if o~=root and inside(o,root) then
            local label,key=identity(o)
            if key and learned[key]==false then return nil end
            if label and key and learned[key] and learned[key]~=label then return nil end
            label=label or (key and learned[key])
            if label then
                local q=tonumber(o:GetAttribute("Quantity") or o:GetAttribute("Count") or o:GetAttribute("Amount"))
                if label~=name or not q or q<1 or q%1~=0 then return nil end
                sum+=q
            elseif key or (o:IsA("ImageLabel") or o:IsA("ImageButton")) and o.Image and o.Image~="" and normal(o.Name)~="plus" then
                return nil
            end
        end
    end
    return sum
end
local function side(box,label,name)
    local h=find(box,label,false)
    return h and amount(h.Parent,name)
end
local taskHandle,device
local function press(o)
    if not o then reason="Кнопка не найдена или неоднозначна"; return false end
    if not visible(o) or o.Active==false or o.Interactable==false then reason="Кнопка недоступна"; return false end
    local center=o.AbsolutePosition+o.AbsoluteSize/2
    local hits=pg:GetGuiObjectsAtPosition(center.X,center.Y)
    if not inside(hits[1],o) then reason="Перекрыта кнопка "..o.Name; return false end
    device=device or UIS:CreateVirtualInput()
    if not device then reason="Roblox не предоставил VirtualInput"; return false end
    device:SendMouseButton(center,Enum.UserInputType.MouseButton1,true,0)
    device:SendMouseButton(center,Enum.UserInputType.MouseButton1,false,0)
    return true
end
function TradeBackend.stopTradeBot()
    if taskHandle then task.cancel(taskHandle); taskHandle=nil end
end
TradeBackend.cleanupTradeBot=TradeBackend.stopTradeBot
function TradeBackend.startTradeBot()
    local give,want=state.give.name,state.want.name
    local g,w=state.giveQuantity,state.wantQuantity
    local token=state.generation
    local phase,last="Телефон",nil
    local pick,oldCount,which
    local function go(root,label,nextPhase)
        local target=find(root,label,true)
        if press(target) then phase=nextPhase end
        if not target then reason="Ищу кнопку "..label end
    end
    local function matches(box,left,right)
        return side(box,left,give)==g and side(box,right,want)==w
    end
    local function step()
        nodes=snapshot()
        reason=nil
        if phase=="Телефон" then
            if screen("my listings") then phase="Мои объявления"
            elseif screen("post listing") then phase="Создание"
            elseif find(pg,"view my listings",true) then
                local empty=false
                for _,o in ipairs(nodes) do if caption(o):match("^0%s*/%s*%d+ listings$") then empty=true end end
                if empty then go(pg,"post a listing","Создание") else go(pg,"view my listings","Мои объявления") end
            else go(pg,"trading hub phone","Телефон") end
        elseif phase=="Мои объявления" then
            local box=screen("my listings")
            if matches(box,"you","them") then go(box,"offers","Входящие")
            elseif box then
                for _,o in ipairs(nodes) do
                    if inside(o,box) then
                        local a,b=caption(o):match("^listing%s+(%d+)%s*/%s*(%d+)$")
                        if a then
                            if tonumber(a)<tonumber(b) then go(box,"next",phase) else go(box,"back","Новая публикация") end
                            return
                        end
                    end
                end
                reason="Не распознаны стороны или номер объявления"
            end
        elseif phase=="Новая публикация" then go(pg,"post a listing","Создание")
        elseif phase=="Создание" then
            local box=screen("post listing")
            local a,b=side(box,"you",give),side(box,"them",want)
            if a==nil or b==nil then reason="Не удалось прочитать предмет или количество"; return end
            if a==g and b==w then go(box,"post listing","Цена публикации"); return end
            if a>g or b>w then reason="Лишние предметы в форме"; return end
            which=a<g and "you" or "them"
            pick=which=="you" and give or want
            oldCount=which=="you" and a or b
            go(find(box,which,false).Parent,"+","Выбор питомца")
        elseif phase=="Выбор питомца" then
            local box=screen("backpack") or screen("journal") or screen("rarity")
            if not box then reason="Жду рюкзак или журнал"; return end
            learn(box)
            local target=find(box,pick,true)
            if not target then
                for _,o in ipairs(nodes) do
                    if inside(o,box) and button(o) then
                        local name,key=identity(o)
                        if (name or learned[key])==pick then target=o; break end
                    end
                end
            end
            if target then if press(target) then phase="Добавление" end; return end
            for _,o in ipairs(nodes) do
                if inside(o,box) and o:IsA("TextBox") and o.Text=="" then
                    o:CaptureFocus()
                    if UIS:GetFocusedTextBox()==o then device:SendTextInput(pick); o:ReleaseFocus() end
                    return
                end
            end
            if find(box,"pets",true) then go(box,"pets",phase) else reason="Жду доступного "..pick end
        elseif phase=="Добавление" then
            if screen("add item") then go(screen("add item"),"add","Проверка выбора")
            elseif screen("post listing") then phase="Проверка выбора" end
        elseif phase=="Проверка выбора" then
            if side(screen("post listing"),which,pick)==oldCount+1 then phase="Создание" end
        elseif phase=="Цена публикации" then go(screen("want to post this listing for 100 bucks?"),"yes","Опубликовано")
        elseif phase=="Опубликовано" then
            local box=screen("my listings")
            if matches(box,"you","them") then go(box,"offers","Входящие")
            elseif not box then go(pg,"view my listings",phase) end
        elseif phase=="Входящие" then
            local box=screen("offers")
            for _,o in ipairs(nodes) do
                if box and button(o) and inside(o,box) and find(o,"accept",true)==o then
                    local row=o.Parent
                    while row and inside(row,box) and find(row,"accept",true)==o do
                        if find(row,"decline",true) and matches(row,"you","them") then go(row,"accept","Проверка сделки"); return end
                        row=row.Parent
                    end
                end
            end
            reason="Жду точный оффер"
        elseif phase=="Проверка сделки" then
            local box=screen("confirm trade")
            if matches(box,"you give","you gain") then go(box,"confirm trade","Подтверждение") else reason="Жду совпадения обеих сторон" end
        elseif phase=="Подтверждение" then
            if screen("trade receipt") then phase="Квитанция"; return end
            local box=screen("confirm trade")
            if matches(box,"you give","you gain") and find(box,"this cannot be undone. complete trade?",false) then go(box,"accept","Квитанция") end
        elseif phase=="Квитанция" then
            local box=screen("trade receipt")
            if amount(box,want)==w and press(find(box,"thanks!",true)) then incrementSuccess(); phase="После сделки" end
        elseif phase=="После сделки" then
            if find(pg,"post a listing",true) then go(pg,"post a listing","Создание")
            else go(screen("my listings"),"back",phase) end
        end
    end
    local function poll()
        taskHandle=nil
        if token~=state.generation or not state.running or not alive then return end
        local ok,err=pcall(step)
        local msg=phase.." · "..(ok and (reason or "Жду экран") or tostring(err))
        if msg~=last then setStatus(msg); addLog("TRADE",msg); last=msg end
        taskHandle=task.delay(phase=="Входящие" and 1 or 0.3,poll)
    end
    taskHandle=task.delay(0,poll)
    return true
end
