function love.load()
    camera = require 'libraries/camera'
    NPC = require 'npc'

    cam = camera()

    anim8 = require 'libraries/anim8'
    love.graphics.setDefaultFilter("nearest", "nearest")

    sti = require 'libraries/sti'
    gameMap = sti('maps/cave.lua')
    gameMap:resize(love.graphics.getWidth()*2, love.graphics.getHeight())
    currentMap = "map2"

    player = {}
    player.speed = 5
    player.spriteSheet = love.graphics.newImage('sprites/player-sheet.png')
    player.grid = anim8.newGrid( 12, 18, player.spriteSheet:getWidth(), player.spriteSheet:getHeight() )

    player.animations = {}
    player.animations.down = anim8.newAnimation( player.grid('1-4', 1), 0.2 )
    player.animations.left = anim8.newAnimation( player.grid('1-4', 2), 0.2 )
    player.animations.right = anim8.newAnimation( player.grid('1-4', 3), 0.2 )
    player.animations.up = anim8.newAnimation( player.grid('1-4', 4), 0.2 )

    player.anim = player.animations.left

    player.currHp = 100
    player.maxHp = 100

    playerBullets = {}
    player.shootCooldown = 0
    player.shootDelay = 0.35
    player.bulletSpeed = 600
    player.bulletDamage = 1

    myNPC = NPC.new('sprites/player-sheet.png', 796, 216, 80, 0)
    drNPC = NPC.new('sprites/player-sheet.png', 200, 900, 50, 50)
    myNPC.map = "map1"
    drNPC.map = "map3"
    jeanneHelpAccepted = false
    Enemy = require 'enemy'
    enemies = {}
    projectiles = {}

    projectileImage = love.graphics.newImage('sprites/projectile.png')

    projectileTimer = 0
    projectileSpawnTime = 2

    Inventory = require 'inventory'
    inventory = Inventory.new({
        'sprites/chest.png',
        'sprites/key.png',
        'sprites/potion.png',
        'sprites/sword.png',
    })

    -- Narrator: ink + talkies wrapper. See narrator.lua.
    narrator = require 'narrator'
    narrator:init()

    characterJeanne = narrator:newCharacter("Jeanne",  "sprites/jeanne.png")
    characterMark   = narrator:newCharacter("Mark", "sprites/mark.png")

    -- Seed the ink variable `has_potion` from the live inventory right before
    -- each conversation. Bella's script uses it to branch; the doctor's
    -- script ignores it, but it's harmless to pass.
    local function questContext()
    return {
        has_potion = inventory:hasItem("potion"),
        room_cleared = roomCleared,
        with_jeanne = jeanneHelpAccepted,
    }
    end 

    narrator:bindNPC(myNPC, characterJeanne, "Jeanne_script", questContext)
    narrator:bindNPC(drNPC, characterMark,   "Mark",    questContext)

     --Tag handler: the doctor's ink ends his "gives you a potion" line with
    -- '# give sword`. When that tag flows through the narrator, add a
    -- sword to the inventory (but only if the player doesn't already have
    -- one, so repeat visits don't stack).
    narrator.onTag = function(tag)
        print("Tag received: [" .. tostring(tag) .. "]")

    if tag == "Accept Jeanne's help" then
        if not jeanneHelpAccepted then
            jeanneHelpAccepted = true
            player.maxHp = player.maxHp + 20
            player.currHp = player.currHp + 20
        end

    elseif tag == "Start boss fight" then
        startBossFight()
    end
end

    -- Font for the floating "E" key prompt.
    promptFont = love.graphics.newFont(14)

    resetGame()
    
    gameState = "mainMenu"
end

function resetGame()
    -- reset player x,y to start positions
    --player.x = 400
    --player.y = 600

    -- Distance (in world pixels) at which the "E" prompt appears.
    --interactRange = 80

    -- Set when the player is close enough to a bound NPC to interact.
    --nearbyNPC = nil
    currentMap = "map1"

    gameMap = sti('maps/cave.lua')
    gameMap:resize(love.graphics.getWidth()*2, love.graphics.getHeight())

    enemies = {}
    projectiles = {}
    playerBullets = {}

    currentWave = 0
    waveTimer = 1
    wavesDone = false
    roomCleared = false
    projectileSpeedMult = 1
    myNPC.map = "map1"
    myNPC.x, myNPC.y = 796, 216
    jeanneHelpAccepted = false
    player.maxHp = 100

    drNPC.map = "map3"
    drNPC.x, drNPC.y = 600, 400
    bossStarted = false
    bossDefeated = false
    boss = nil

    player.x = 400
    player.y = 600
    player.currHp = player.maxHp

    interactRange = 80
    nearbyNPC = nil
end

function fireBullet()
    -- Mouse position converted from screen space to world space
    local mx, my = cam:mousePosition()
    local dx, dy = mx - player.x, my - player.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len == 0 then return end

    table.insert(playerBullets, {
        x = player.x,
        y = player.y,
        vx = dx / len * player.bulletSpeed,
        vy = dy / len * player.bulletSpeed,
        damage = player.bulletDamage,
        radius = 30,   -- hit radius against enemies
    })
end

function updatePlayerBullets(dt)
    local mapW = gameMap.width * gameMap.tilewidth
    local mapH = gameMap.height * gameMap.tileheight

    for i = #playerBullets, 1, -1 do
        local b = playerBullets[i]
        b.x = b.x + b.vx * dt
        b.y = b.y + b.vy * dt

        local remove = false

        -- Hit a tree, or left the map
        if treeAt(b.x, b.y) or b.x < 0 or b.y < 0 or b.x > mapW or b.y > mapH then
            remove = true
        end

        -- Hit an enemy
        if not remove then
            for _, enemy in ipairs(enemies) do
                local dx, dy = enemy.x - b.x, enemy.y - b.y
                if math.sqrt(dx * dx + dy * dy) < (enemy.hitRadius or b.radius) then
                    enemy.hp = (enemy.hp or 3) - b.damage
                    remove = true
                    break
                end
            end
        end

        if remove then table.remove(playerBullets, i) end
    end

    -- Clear out dead enemies
    for i = #enemies, 1, -1 do
        if enemies[i].hp and enemies[i].hp <= 0 then
            table.remove(enemies, i)
        end
    end
end

-- Check if a world position collides with a tile on the Trees layer
function treeAt(x, y)
    local layer = gameMap.layers["Trees"]
    if not layer then
        return false
    end
    local tx = math.floor(x / gameMap.tilewidth) + 1
    local ty = math.floor(y / gameMap.tileheight) + 1
    return layer.data[ty] and layer.data[ty][tx]
end

-- Find the closest bound NPC within interactRange (or nil).
function findNearbyNPC()
    local closest, closestDist = nil, interactRange
    for _, npc in ipairs(narrator._boundNPCs) do
    if npc.map == currentMap then
        local dx = npc.x - player.x
        local dy = npc.y - player.y
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist <= closestDist then
            closest, closestDist = npc, dist
            end
        end
    end
    return closest
end

function love.update(dt)
    if gameState ~= "play" then return end
    local dialogueOpen = narrator:isOpen()
    
    player.shootCooldown = math.max(0, player.shootCooldown - dt)

    if not dialogueOpen and (currentMap == "map2" or currentMap == "map3")
    and love.mouse.isDown(1) and player.shootCooldown == 0 then
        fireBullet()
        player.shootCooldown = player.shootDelay
    end

    -- Freeze the player while a dialog is on screen so the conversation feels
    -- grounded. NPCs are paused via narrator:bindNPC's update wrapper.
    if not dialogueOpen then
        local isMoving = false
        local oldX, oldY = player.x, player.y

        if love.keyboard.isDown("d") then
            player.x = player.x + player.speed
            player.anim = player.animations.right
            isMoving = true
        end

        if love.keyboard.isDown("a") then
            player.x = player.x - player.speed
            player.anim = player.animations.left
            isMoving = true
        end

        if love.keyboard.isDown("s") then
            player.y = player.y + player.speed
            player.anim = player.animations.down
            isMoving = true
        end

        if love.keyboard.isDown("w") then
            player.y = player.y - player.speed
            player.anim = player.animations.up
            isMoving = true
        end

        -- Collision: check each axis separately so player slides along walls
        if treeAt(player.x, oldY) then player.x = oldX end
        if treeAt(player.x, player.y) then player.y = oldY end

        if isMoving == false then
            player.anim:gotoFrame(2)
        end
    else
        -- Hold the idle pose during conversation.
        player.anim:gotoFrame(2)
    end

    checkGameOverZone()
    player.anim:update(dt)

    -- Update camera position
    cam:lookAt(player.x, player.y)

    -- This section prevents the camera from viewing outside the background
    -- First, get width/height of the game window
    local w = love.graphics.getWidth()
    local h = love.graphics.getHeight()

    -- Left border
    if cam.x < w/2 then
        cam.x = w/2
    end

    -- Right border
    if cam.y < h/2 then
        cam.y = h/2
    end

    -- Get width/height of background
    local mapW = gameMap.width * gameMap.tilewidth
    local mapH = gameMap.height * gameMap.tileheight

    -- Right border
    if cam.x > (mapW - w/2) then
        cam.x = (mapW - w/2)
    end
    -- Bottom border
    if cam.y > (mapH - h/2) then
        cam.y = (mapH - h/2)
    end

    if myNPC.map == currentMap then myNPC:update(dt) end
    if drNPC.map == currentMap then drNPC:update(dt) end
    
    if (currentMap == "map2" or currentMap == "map3") and not dialogueOpen then

    updatePlayerBullets(dt)

    if currentMap == "map2" then
        updateWaves(dt)
        if not wavesDone then
            projectileTimer = projectileTimer - dt
            if projectileTimer <= 0 then
                spawnWallProjectile()
                projectileTimer = 3
            end
        end
    else
        updateBoss(dt)
    end

    -- (your enemy update loop and projectile loop stay as they are)
    
        -- Update all three enemies
        for _, enemy in ipairs(enemies) do
            enemy:update(dt, player, projectiles)
        end
    
        -- Update projectiles
        for i = #projectiles, 1, -1 do
            local p = projectiles[i]
    
            p.x = p.x + p.vx * dt * projectileSpeedMult
            p.y = p.y + p.vy * dt * projectileSpeedMult
    
            -- Check projectile collision with player
            local dx = player.x - p.x
            local dy = player.y - p.y
            local dist = math.sqrt(dx * dx + dy * dy)
    
            if dist < 24 then
                player.currHp = math.max(0, player.currHp - p.damage)
                table.remove(projectiles, i)
    
            -- Remove projectiles that leave the map
            elseif p.x < 0 or p.y < 0 or
                   p.x > gameMap.width * gameMap.tilewidth or
                   p.y > gameMap.height * gameMap.tileheight then
    
                table.remove(projectiles, i)
            end
        end
    end
    
    if player.currHp <= 0 then
    if bossStarted and not bossDefeated then
        gameState = "ending1"      -- killed by Mark
    else
        gameState = "gameOver"
    end
end

    -- Refresh proximity once per frame, only when no dialog is showing.
    if dialogueOpen then
        nearbyNPC = nil
    else
        nearbyNPC = findNearbyNPC()
    end

    narrator:update(dt)
end

-- Small "E" key hint floating above an NPC's head.
function drawInteractPrompt(npc)
    local prevFont = love.graphics.getFont()
    love.graphics.setFont(promptFont)

    local label = "E"
    local textW = promptFont:getWidth(label)
    local textH = promptFont:getHeight()
    local padX, padY = 6, 3
    local boxW = textW + padX * 2
    local boxH = textH + padY * 2
    local boxX = math.floor(npc.x - boxW / 2)
    local boxY = math.floor(npc.y - 50 - boxH)

    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.rectangle("fill", boxX, boxY, boxW, boxH, 4, 4)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.rectangle("line", boxX, boxY, boxW, boxH, 4, 4)
    love.graphics.print(label, boxX + padX, boxY + padY)

    love.graphics.setFont(prevFont)
end

local endingText = {
    ending1 = { title = "Ending 1/3", body = "Stand Proud You were Strong" },   -- killed by Mark
    ending2 = { title = "Ending 2/3", body = "Let's get the hell out of here together" },   -- beat Mark with Jeanne
    ending3 = { title = "Ending 3/3", body = "Was Jeanne in on this as well?" },   -- beat Mark alone
}

function drawEndingScreen(state)
    local w = love.graphics.getWidth()
    local h = love.graphics.getHeight()
    local e = endingText[state]

    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, 0, w, h)

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(e.title, 0, h * 0.2, w, "center")
    love.graphics.printf(e.body, w * 0.15, h * 0.35, w * 0.7, "center")
    love.graphics.printf("Press Enter to return to the menu", 0, h * 0.8, w, "center")
end

function love.draw()
    if gameState == "mainMenu" then
        local w = love.graphics.getWidth()
        local h = love.graphics.getHeight()
        love.graphics.printf("Press Enter to start", 0, h/2, w, "center")
    elseif gameState == "play" then
        cam:attach()
            gameMap:drawLayer(gameMap.layers["Ground"])
            player.anim:draw(player.spriteSheet, player.x, player.y, nil, 3, nil, 6, 9)
            
            if myNPC.map == currentMap then myNPC:draw() end
            if drNPC.map == currentMap then drNPC:draw() end

            if currentMap == "map2" or currentMap == "map3" then
                love.graphics.setColor(0.4, 0.8, 1)   
                for _, b in ipairs(playerBullets) do
                    local angle = math.atan2(b.vy, b.vx)
                    love.graphics.draw(projectileImage, b.x, b.y, angle, 0.1, 0.1,
                    projectileImage:getWidth() / 2, projectileImage:getHeight() / 2)
                end
                love.graphics.setColor(1, 1, 1)

                -- Draw enemies
                for _, enemy in ipairs(enemies) do
                    enemy:draw()
                end
            
                for _, p in ipairs(projectiles) do
                    local angle = math.atan2(p.vy, p.vx)
                
                    love.graphics.draw(
                        projectileImage,
                        p.x,
                        p.y,
                        angle,
                        p.scale,
                        p.scale,
                        projectileImage:getWidth() / 2,
                        projectileImage:getHeight() / 2
                    )
                end
            
                love.graphics.setColor(1, 1, 1)
            end

            if gameMap.layers["Trees"] then
                gameMap:drawLayer(gameMap.layers["Trees"])
            end

            if nearbyNPC then
                drawInteractPrompt(nearbyNPC)
            end
        cam:detach()
        drawHPBar()
        if boss and bossStarted and not bossDefeated then
            love.graphics.setColor(0.3, 0.3, 0.3)
            love.graphics.rectangle("fill", 250, 60, 300, 16)
            love.graphics.setColor(1, 0, 0)
            love.graphics.rectangle("fill", 250, 60, 300 * math.max(0, boss.hp / boss.maxHp), 16)
            love.graphics.setColor(1, 1, 1)
            love.graphics.rectangle("line", 250, 60, 300, 16)
end


        if currentMap == "map2" then
            love.graphics.print("Wave " .. math.max(currentWave, 1) .. "/" .. #waves, 10, 30)
        end

        love.graphics.print("x = " .. math.floor(player.x) .. " y = " .. math.floor(player.y), 10, 10)
        inventory:draw()

        -- Dialogue UI is drawn last so it sits on top of everything.
        narrator:draw()
    elseif gameState == "gameOver" then
        love.graphics.print("Game Over Press Enter to start again", 400, 200)
    elseif endingText[gameState] then
    drawEndingScreen(gameState)
end
end

function love.keypressed(key)

    if key == "return" and gameState == "mainMenu" then
        resetGame()
        gameState = "play"
        return
    end

    if key == "return" and gameState == "gameOver" then
        resetGame()
        gameState = "mainMenu"
        return
    end

    if key == "return" and endingText[gameState] then
    resetGame()
    gameState = "mainMenu"
    return
end

    if key == "escape" then
        love.event.quit()
    end
    if key == "return" and gameState == "victory" then
    resetGame()
    gameState = "mainMenu"
    return
end

    if narrator:isOpen() then
        -- Inside a dialog: advance / pick options.
        if key == "space" or key == "return" then
            narrator:onAction()
        elseif key == "up" then
            narrator:prevOption()
        elseif key == "down" then
            narrator:nextOption()
        end
    else
        -- Outside a dialog: E starts a conversation with the closest NPC.
        if key == "e" and nearbyNPC then
            narrator:startScript(nearbyNPC)
        end
    end
end

function drawHPBar()
    local x = 500
    local y = 20
    local width = 200
    local height = 20

    -- Background
    love.graphics.setColor(0.3, 0.3, 0.3)
    love.graphics.rectangle("fill", x, y, width, height)

    -- Current health
    local hpWidth = width * (player.currHp / player.maxHp)

    love.graphics.setColor(0, 1, 0)
    love.graphics.rectangle("fill", x, y, hpWidth, height)

    -- Border
    love.graphics.setColor(1, 1, 1)
    love.graphics.rectangle("line", x, y, width, height)

    love.graphics.print("HP: " .. player.currHp .. "/" .. player.maxHp, x, y + 25)

    love.graphics.setColor(1, 1, 1)
end

function checkGameOverZone()
    local inZone = player.x >= 400 and player.x <= 700
               and player.y >= 0 and player.y <= 40
    if not inZone then return end

    if currentMap == "map1" then
        changeMap('maps/map2.lua', 500, 900)
    elseif currentMap == "map2" and roomCleared then
        changeMap('maps/map3.lua', 500, 900)
    end
end

local ENEMY_SPRITE = 'enemies/eldritch-beast-with-skull-head-walking-forward-dbc4-spritesheet.png'

spawnPoints = {
    {400, 400}, {700, 400}, {600, 700},
    {300, 600}, {800, 600}, {500, 300},
    {900, 400}, {300, 300}, {700, 800},
}

waves = {
    { count = 3, projectileSpeed = 1.0 },
    { count = 6, projectileSpeed = 1.3 },
    { count = 9, projectileSpeed = 1.6 },
}
waveDelay = 2

function spawnNextWave()
    currentWave = currentWave + 1
    local wave = waves[currentWave]
    projectileSpeedMult = wave.projectileSpeed

    for i = 1, wave.count do
        local pos = spawnPoints[i]
        table.insert(enemies, Enemy.new(ENEMY_SPRITE, pos[1], pos[2], {
            frameW = 128,
            frameH = 128,
            damage = 10,
            shootInterval = 2,
            hp = 3,
        }))
    end
    waveTimer = waveDelay
end
function fireCone(ox, oy, tx, ty, count, spreadDeg, speed, damage)
    local base = math.atan2(ty - oy, tx - ox)   -- angle toward the target
    local spread = math.rad(spreadDeg)

    for i = 1, count do
        local t = (count == 1) and 0.5 or (i - 1) / (count - 1)
        local angle = base - spread / 2 + spread * t

        table.insert(projectiles, {
            x = ox,
            y = oy,
            vx = math.cos(angle) * speed,
            vy = math.sin(angle) * speed,
            damage = damage,
            scale = 0.1,
        })
    end
end

function startBossFight()
    bossStarted = true
    drNPC.map = nil            -- Mark's NPC form disappears
    projectiles = {}
    projectileTimer = 1

    boss = Enemy.new(ENEMY_SPRITE, 600, 400, {
        frameW = 128,
        frameH = 128,
        damage = 20,
        shootInterval = 9999,   -- disable the default single shot
    })
    boss.hp = 40
    boss.maxHp = 40
    boss.hitRadius = 70
    bossShotTimer = 1.5         -- delay before the first cone
    table.insert(enemies, boss)
end

function updateBoss(dt)
    if not bossStarted or bossDefeated then return end

    -- Boss died (removed from enemies by updatePlayerBullets)
    if #enemies == 0 then
        bossDefeated = true
        projectiles = {}
        if jeanneHelpAccepted then
            gameState = "ending2"   -- beat Mark with Jeanne
        else
            gameState = "ending3"   -- beat Mark alone
        end
        return
    end

    local frac = boss.hp / boss.maxHp
    local interval, count, spread
    if frac <= 0.33 then
        projectileSpeedMult, interval = 1.3, 2
        count, spread = 9, 80
    elseif frac <= 0.66 then
        projectileSpeedMult, interval = 1.15, 2.5
        count, spread = 7, 60
    else
        projectileSpeedMult, interval = 1.0, 3
        count, spread = 5, 45
    end

    bossShotTimer = bossShotTimer - dt
    if bossShotTimer <= 0 then
        fireCone(boss.x, boss.y, player.x, player.y, count, spread, 250, 15)
        bossShotTimer = interval
    end

    -- (optional) wall shots, slower so it isn't overwhelming
    projectileTimer = projectileTimer - dt
    if projectileTimer <= 0 then
        spawnWallProjectile()
        projectileTimer = 6
    end
end

function updateWaves(dt)
    if wavesDone or #enemies > 0 then return end

    if currentWave >= #waves then
        wavesDone = true
        roomCleared = true
        projectiles = {}
        if jeanneHelpAccepted then
            myNPC.map = "map2"
            myNPC.x, myNPC.y = 500, 700   -- pick a free spot
        end
        return
    end

    waveTimer = waveTimer - dt
    if waveTimer <= 0 then
        spawnNextWave()
    end
end

function changeMap(mapName, spawnX, spawnY)
    print("changeMap called:", mapName, player and player.y)
    gameMap = sti(mapName)
    gameMap:resize(love.graphics.getWidth()*2, love.graphics.getHeight())

    player.x = spawnX
    player.y = spawnY

    nearbyNPC = nil

    if mapName == 'maps/map2.lua' then
        currentMap = "map2"

        enemies = {}
        projectiles = {}
        playerBullets = {}
        
        currentWave = 0
        waveTimer = 1
        wavesDone = false
        roomCleared = false
        projectileTimer = 0
        projectileSpeedMult = 1
    end

    if mapName == 'maps/map3.lua' then
        currentMap = "map3"
        enemies = {}
        projectiles = {}
        playerBullets = {}
        projectileTimer = 0
        projectileSpeedMult = 1
        bossStarted = false
        bossDefeated = false
        boss = nil
        drNPC.map = "map3"
        drNPC.x, drNPC.y = 600, 400
end
end



function spawnWallProjectile()
    local mapW = gameMap.width * gameMap.tilewidth
    local mapH = gameMap.height * gameMap.tileheight

    local speed = 250

    -- Y-axis: Divide map into 200-pixel sections
    local ySections = math.floor(mapH / 200)

    for i = 0, ySections - 1 do

        -- Generate separate random Y positions
        local leftY = love.math.random(i * 200 + 1, (i + 1) * 200 - 1)
        local rightY = love.math.random(i * 200 + 1, (i + 1) * 200 - 1)

        -- Left side: Shoot straight right
        table.insert(projectiles, {
            x = 0,
            y = leftY,
            vx = speed,
            vy = 0,
            damage = 10,
            scale = 0.1
        })

        -- Right side: Shoot straight left
        table.insert(projectiles, {
            x = mapW,
            y = rightY,
            vx = -speed,
            vy = 0,
            damage = 10,
            scale = 0.1
        })
    end

    -- X-axis: Divide map into 300-pixel sections
    local xSections = math.floor(mapW / 300)

    for i = 0, xSections - 1 do

        local randomX = love.math.random(i * 300 + 1, (i + 1) * 300 - 1)

        -- Top side: Shoot straight down
        table.insert(projectiles, {
            x = randomX,
            y = 0,
            vx = 0,
            vy = speed,
            damage = 10,
            scale = 0.1
        })
    end
end

