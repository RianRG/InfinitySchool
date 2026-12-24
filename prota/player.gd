extends CharacterBody2D
class_name Player

# ===============================
# NODES
# ===============================
@onready var sprite: Sprite2D = $texture
@onready var reflexion: Sprite2D = $reflexion
@onready var camera = get_parent().get_node("Camera2D")
@onready var particles = $CPUParticles2D
@onready var loseStreak: Timer = $loseStreakTimer
@onready var canvasModulate: CanvasModulate = $"../CanvasModulate"
@onready var walkstart = $WalkStart
@onready var walkidle = $Walkidle
@onready var flash = CanvasLayer.new()
@onready var waterparticles = $CPUParticles2D2
@onready var rastro: GPUParticles2D = $GPUParticles2D
@onready var damage_effect: AnimatedSprite2D = $DamageEffect

#pegamos o token quando voc esta lendo isso pela segunda vez



# ========== 
# LIFE HUD
# ==========

@onready var playerHud: Control = $PlayerHUD
@onready var healthSprite = $PlayerHUD/CanvasLayer/HealthSprite
@onready var energySprite = $PlayerHUD/CanvasLayer/EnergySprite

@onready var healthColor: Color = healthSprite.modulate
@onready var energyColor: Color = energySprite.modulate

var healthTween: Tween
var energyTween: Tween
var healthHudId := 0
var energyHudId := 0


var stairMaps: Array = [];
var tile: Array = [];
var currentTileName;


func fade_out_audio(bus_name := "Master", duration := 1.0, target_db := -40.0):
	var bus_index = AudioServer.get_bus_index(bus_name)
	if bus_index == -1:
		return
	
	var original_db = AudioServer.get_bus_volume_db(bus_index)
	var tween = create_tween()
	tween.tween_method(
		func(db): AudioServer.set_bus_volume_db(bus_index, db),
		original_db,
		target_db,
		duration
	)

func getTileName() -> String:
	var search_position := global_position + Vector2(0, 10)

	for node in get_tree().get_nodes_in_group("tilemap"):
		if not node is TileMapLayer:
			continue

		var tile_map := node as TileMapLayer
		var tile_pos := tile_map.local_to_map(
			tile_map.to_local(search_position)
		)

		var tile_data := tile_map.get_cell_tile_data(tile_pos)

		if tile_data == null:
			continue

		var floor_type = tile_data.get_custom_data("floor_type")

		if floor_type != null and str(floor_type) != "":
			return str(floor_type)

	return ""

# Timers gerenciados
var dash_timer: Timer
var dash_cooldown_timer: Timer
var attack_cooldown_timer: Timer
var kokusen_timer: Timer
var spin_timer: Timer
var spin_end_timer: Timer
var heal_timer: Timer
var invincible_timer: Timer
var parry_timer: Timer
var parry_cooldown_timer: Timer

# ===============================
# EXPORTS
# ===============================
@export_category("Basics")
@export var friction = 0.2
@export var acc = 0.35
@export var bulletNode: PackedScene
@export var totalHealth=12
@export var totalEnergy=10


var _health = totalHealth
var health:
	get:
		return _health
	set(value):
		var old = _health
		_health = clamp(value, 0, totalHealth)
		updateHealthHUD(old, _health)

var _energy = 0
var energy:
	get:
		return _energy
	set(value):
		var old = _energy
		_energy = clamp(value, 0, totalEnergy)
		updateEnergyHUD(old, _energy)
# Energy costs
var kokusenEnergyCost = 5
var spinEnergyCost = 4
var healthEnergyCost = 3

@onready var hit: AudioStreamPlayer = $Hit

var RUNSPEED: float = 180.0
var WALKSPEED: float = 110.0
var SPINSPEED: float = 260.0

@export_category("Movement")
@export var SPEED: float = 190.0
@export var JUMP_VELOCITY = -400.0

@export_category("Dash Settings")
@export var dash_speed := 600.0
@export var dash_time := 0.18
@export var dash_cooldown := 0.7

@export_category("Attack Settings")
@export var base_attack_cooldown := 0.3
@export var combo_attack_cooldown := 0.6
@export var attack_dash_speed := 10.0
@export var attack_duration := 0.5
@export var combo_window := 0.6

@export_category("Parry Settings")
@export var parry_duration := 0.3   # tempo da janela de parry
@export var parry_cooldown := 0.8   # espera DEPOIS do parry terminar para usar de novo
@onready var parryBox: CollisionShape2D = $parryBox/parryBox
var parriedEnemy: bool = false
var canParry: bool = true

@export_category("Knockback Settings")
@export var knockback_decay := 1500.0


@export_category("Kokusen Settings")
@export var kokusen_freeze_duration := 1.4
const kokusenVfxScene = preload("res://assets/vfx/kokusenVFX.tscn")
const spinVfxScene = preload("res://assets/vfx/SpinVFX.tscn")


@export_category("Spin Settings")
@export var spin_startup_duration := 0.5
@export var spin_duration := 6.0
@export var spin_end_duration := 0.3

@export_category("Objects")
@export var _animationTree: AnimationTree = null
@export var invencibleTime:=2.0

@export_category("Footsteps")
@export var footstep_distance := 60.0 

var _footstep_accumulator := 0.0
var _last_footstep_position := Vector2.ZERO

@export_category("Ghost")
@export var ghost_distance := 60.0 
@export var ghost_node : PackedScene

var _ghost_accumulator := 0.0
var _last_ghost_position := Vector2.ZERO


var originalColor:=Color.WHITE
# ===============================
# STATE MACHINE
# ===============================
enum PlayerState {
	IDLE,
	MOVING,
	DASHING,
	ATTACKING,
	KOKUSEN,
	PARRYING,
	SPINNING_STARTUP,
	SPINNING,
	SPIN_END,
	HEALING,
	DEAD
}

var current_state: PlayerState = PlayerState.IDLE
var _stateMachine

# ===============================
# MOVEMENT & COMBAT
# ===============================
var move_velocity: Vector2 = Vector2.ZERO
var external_velocity: Vector2 = Vector2.ZERO
var dash_velocity: Vector2 = Vector2.ZERO
var lastDirection = Vector2.LEFT

var attackCounter = 0
var isRunning = false
var canDash = true
var canAttack = true
var spin_started = false
var canHeal=true
var canTakeDamage=true
var ignoreInvincible=false
var was_moving = false
var is_dead = false
var is_dashing = false
@onready var defense = 0


# ===============================
# READY
# ===============================
func _ready():
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	
	if Global.checkpointPos != Vector2(-999, -999):
		global_position = Global.checkpointPos
	
	_stateMachine = _animationTree["parameters/playback"]
	_animationTree.active = true
	originalColor = sprite.modulate
	_setup_timers()
	stairMaps = get_tree().get_nodes_in_group("stairs")
	reflexion.frame = sprite.frame
	
	# Garante que a parryBox começa desligada
	parryBox.set_deferred("disabled", true)
	
	await fade_out_whiteout()
	

func _setup_timers():
	# Dash timer
	dash_timer = Timer.new()
	dash_timer.one_shot = true
	dash_timer.timeout.connect(_on_dash_timer_timeout)
	add_child(dash_timer)
	
	# Dash cooldown
	dash_cooldown_timer = Timer.new()
	dash_cooldown_timer.one_shot = true
	dash_cooldown_timer.timeout.connect(_on_dash_cooldown_timeout)
	add_child(dash_cooldown_timer)
	
	# Attack cooldown
	attack_cooldown_timer = Timer.new()
	attack_cooldown_timer.one_shot = true
	attack_cooldown_timer.timeout.connect(_on_attack_cooldown_timeout)
	add_child(attack_cooldown_timer)
	
	# Kokusen timer
	kokusen_timer = Timer.new()
	kokusen_timer.one_shot = true
	kokusen_timer.timeout.connect(_on_kokusen_timer_timeout)
	add_child(kokusen_timer)
	
	# Spin timer
	spin_timer = Timer.new()
	spin_timer.one_shot = true
	spin_timer.timeout.connect(_on_spin_timer_timeout)
	add_child(spin_timer)
	
	# Spin end timer
	spin_end_timer = Timer.new()
	spin_end_timer.one_shot = true
	spin_end_timer.timeout.connect(_on_spin_end_timer_timeout)
	add_child(spin_end_timer)
	
	# Heal timer
	heal_timer = Timer.new()
	heal_timer.one_shot=true
	heal_timer.timeout.connect(_on_heal_timer_timeout)
	add_child(heal_timer)
	
	#Invincible Timer
	invincible_timer = Timer.new()
	invincible_timer.one_shot=true
	invincible_timer.timeout.connect(_on_invincible_timer_timeout)
	add_child(invincible_timer)
	
	# Parry Timer (duração da janela)
	parry_timer = Timer.new()
	parry_timer.one_shot=true
	parry_timer.timeout.connect(_on_parry_timer_timeout)
	add_child(parry_timer)
	
	# Parry cooldown (impede spam)
	parry_cooldown_timer = Timer.new()
	parry_cooldown_timer.one_shot=true
	parry_cooldown_timer.timeout.connect(_on_parry_cooldown_timeout)
	add_child(parry_cooldown_timer)
	

# ===============================
# PHYSICS PROCESS
# ===============================
func _physics_process(delta: float) -> void:
	if Global.dialogueActive:
		_stateMachine.travel("idle")
		return
	
	# Decay knockback
	external_velocity = external_velocity.move_toward(Vector2.ZERO, knockback_decay * delta)
	
	# Process current state
	_process_state(delta)
	
	# Handle input (unless locked)
	if _can_handle_input() && health>0:
		_handle_input()
	
	# Update velocity and move
	_update_velocity()
	move_and_slide()
	
	# Update animation
	_update_animation()
	reflexion.frame = sprite.frame
	if is_dashing:
		_ghost_accumulator += global_position.distance_to(_last_ghost_position)
		if _ghost_accumulator >= ghost_distance:
			_ghost_accumulator = 0.0
			addGhost()
		_last_ghost_position = global_position

# ===============================
# STATE MACHINE LOGIC
# ===============================
func _process_state(delta: float):
	match current_state:
		PlayerState.IDLE, PlayerState.MOVING, PlayerState.HEALING:
			_process_movement(delta)
		
		PlayerState.DASHING:
			velocity = dash_velocity
		
		PlayerState.ATTACKING:
			# Movement is set when entering attack state
			pass
		
		PlayerState.PARRYING:
			velocity=Vector2.ZERO
		
		PlayerState.KOKUSEN:
			# Frozen during kokusen
			velocity = Vector2.ZERO
		
		PlayerState.SPINNING_STARTUP:
			velocity = Vector2.ZERO
		
		PlayerState.SPINNING:
			_process_movement(delta)
		
		PlayerState.SPIN_END:
			# PARADO durante recovery
			velocity = Vector2.ZERO
		
		PlayerState.DEAD:
			velocity = Vector2.ZERO
func _can_handle_input() -> bool:
	return current_state in [PlayerState.IDLE, PlayerState.MOVING ]

func _handle_input():
	if Input.is_action_just_pressed("dash"):
		_try_dash()
	
	if Input.is_action_just_pressed("attack"):
		_try_attack()
	
	if Input.is_action_just_pressed("kokusen"):
		_try_kokusen()
	
	if Input.is_action_just_pressed("spin"):
		_try_spin()
		
	if Input.is_action_just_pressed("heal"):
		_try_heal()
	
	if Input.is_action_just_pressed("parry"):
		_try_parry()
	


# ===============================
# MOVEMENT
# ===============================
var direction
func _process_movement(delta: float):
	direction = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	
	
	currentTileName = getTileName()
	if currentTileName == "stairRight":
		if direction.x < 0:
			position.y += delta * 100
		elif direction.x > 0:
			position.y -= delta * 100
	elif currentTileName == "stairLeft":
		if direction.x < 0:
			position.y -= delta * 100
		elif direction.x > 0:
			position.y += delta * 100
	if health<=0: 
		direction=Vector2.ZERO
	if direction != Vector2.ZERO:
		lastDirection = direction
		_update_animation_blend_positions(direction)
		
		var is_moving = direction != Vector2.ZERO
		
		if is_moving:
			if not was_moving: 
				if currentTileName != "water":
					walkstart.emitting = true
					walkidle.emitting = true
				else:
					waterparticles.emitting = true
					was_moving = true
		
		_footstep_accumulator += global_position.distance_to(_last_footstep_position)
		if _footstep_accumulator >= footstep_distance:
			_footstep_accumulator = 0.0
			_play_footstep()
		_last_footstep_position = global_position
		
		
		if isRunning: 
			SPEED=RUNSPEED 
			footstep_distance = 65
		else: 
			SPEED=WALKSPEED
			footstep_distance = 42
		if current_state == PlayerState.SPINNING:
			SPEED=SPINSPEED
			footstep_distance = 100000000
		
		move_velocity.x = lerp(move_velocity.x, direction.normalized().x * SPEED, acc)
		move_velocity.y = lerp(move_velocity.y, direction.normalized().y * SPEED, acc)
		
		walkstart.direction = direction*-1
		walkidle.direction = direction*-1
		
		
		if current_state == PlayerState.IDLE:
			_change_state(PlayerState.MOVING)
		
	else:
		move_velocity = Vector2.ZERO
		walkidle.emitting = false
		waterparticles.emitting = false
		was_moving = false
		
		#move_velocity.x = lerp(move_velocity.x, 0.0, friction)
		#move_velocity.y = lerp(move_velocity.y, 0.0, friction)
		
		if current_state == PlayerState.MOVING and move_velocity.length() < 1.0:
			_change_state(PlayerState.IDLE)
			

func _update_animation_blend_positions(direction: Vector2):
	_animationTree["parameters/kokusen/blend_position"] = direction
	_animationTree["parameters/idle/blend_position"] = direction
	_animationTree["parameters/walk/blend_position"] = direction
	_animationTree["parameters/run/blend_position"] = direction
	_animationTree["parameters/dash/blend_position"] = direction
	_animationTree["parameters/attack/blend_position"] = direction
	_animationTree["parameters/combo/blend_position"] = direction
	_animationTree["parameters/kick/blend_position"] = direction
	_animationTree["parameters/parry/blend_position"] = direction
	

func _play_footstep():
	FootstepsSoundManager.play_footstep(global_position)

# ===============================
# DASH
# ===============================
func _try_dash():
	if not canDash or current_state in [PlayerState.SPINNING, PlayerState.HEALING]:
		return
	_change_state(PlayerState.DASHING)
	is_dashing = true
	#ghost_timer.start()
	canDash = false
	
	var dashDirection = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if dashDirection == Vector2.ZERO:
		dashDirection = lastDirection
	#var direction = snapped(rad_to_deg(dashDirection.angle()), 0.01)
	#particles.direction = dashDirection*-1
	
	#if direction == 45 || direction == -45 || direction == 135 || direction == -135:
		#direction += 90
	
	#particles.angle_max = direction
	#particles.angle_min = direction 
	
	
	dash_velocity = dashDirection.normalized() * dash_speed
	external_velocity = Vector2.ZERO
	move_velocity = Vector2.ZERO
	
	#particles.emitting = false
	dash_timer.start(dash_time)
	dash_cooldown_timer.start(dash_time + dash_cooldown)

func _on_dash_timer_timeout():
	#particles.emitting = false
	dash_velocity = Vector2.ZERO
	_change_state(PlayerState.IDLE)
	is_dashing = false

func _on_dash_cooldown_timeout():
	canDash = true

# ===============================
# ATTACK
# ===============================

func _try_attack():
	if not canAttack or current_state not in [PlayerState.IDLE, PlayerState.MOVING]:
		return
	
	_change_state(PlayerState.ATTACKING)
	hit.play()
	canAttack = false
	
	var attackDirection = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if attackDirection == Vector2.ZERO:
		attackDirection = lastDirection
	
	#j
	loseStreak.start(combo_window)
	if attackCounter == 0: 
		_stateMachine.travel("attack")
	elif attackCounter == 1:
		_stateMachine.travel("combo")
	else:
		_stateMachine.travel("kick")
	
	if attackCounter == 2:
		attackCounter=0
	else:
		attackCounter += 1

	move_velocity = attackDirection.normalized() * (SPEED + attack_dash_speed)
	attack_cooldown_timer.start(base_attack_cooldown)
func _on_attack_cooldown_timeout():
	canAttack = true

# ===============================
# PARRY
# ===============================
func _try_parry():
	# Só pode dar parry se estiver livre, fora de cooldown e vivo
	if not canParry or health <= 0:
		return
	if current_state not in [PlayerState.IDLE, PlayerState.MOVING]:
		return
	
	canParry = false
	parriedEnemy = false
	parryBox.set_deferred("disabled", false)
	var parryDirection = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if parryDirection == Vector2.ZERO:
		parryDirection = lastDirection
	
	move_velocity = parryDirection.normalized() * (SPEED * -1.2)
	_change_state(PlayerState.PARRYING)
	
	parry_timer.start(parry_duration)
	# O cooldown só termina depois que a janela do parry acabou + o tempo de espera
	parry_cooldown_timer.start(parry_duration + parry_cooldown)
	await get_tree().create_timer(0.05).timeout
	if current_state == PlayerState.PARRYING: 
		move_velocity = Vector2.ZERO

func _on_parry_timer_timeout():
	parryBox.set_deferred("disabled", true)
	parriedEnemy = false
	# Só sai do estado se ainda estiver em PARRYING (não tira de DEAD, KOKUSEN, etc.)
	if current_state == PlayerState.PARRYING:
		_change_state(PlayerState.IDLE)

func _on_parry_cooldown_timeout():
	canParry = true

func _on_parry_success(from_position: Vector2):
	parriedEnemy = true
	freezeFrame(0.3, 0.2)
	camera.screenShake(4, 0.5)
	hitFlash()
	apply_knockback(from_position, 200)
	energy+=1
	# Ideias opcionais:
	# energy += 1
	# tocar som/VFX de parry
	# aplicar knockback ou stun no inimigo

# =======
# HEAL
# =======
const healVfxScene: PackedScene = preload("res://assets/vfx/healVfx.tscn")
func _try_heal():
	if !canHeal || current_state in [PlayerState.DASHING, PlayerState.ATTACKING]:
		return
		
	if energy<healthEnergyCost or current_state == PlayerState.DEAD: return
	
	energy-=healthEnergyCost
	health+=3
	

	_change_state(PlayerState.HEALING)
	heal_timer.start(0.6)
	freezeFrame(0.5, 0.5)
	canHeal=false
	
	
	var healVfx = healVfxScene.instantiate() 
	add_child(healVfx)
	healVfx.position = Vector2(0,-20)
		
	
func _on_heal_timer_timeout():
	canHeal=true	
	_change_state(PlayerState.IDLE)

# ===============================
# KOKUSEN
# ===============================
func _try_kokusen():
	if current_state == PlayerState.KOKUSEN:
		return
	if energy<kokusenEnergyCost: return
	
	energy-=kokusenEnergyCost
	
	
	_change_state(PlayerState.KOKUSEN)
	kokusen_timer.start(kokusen_freeze_duration)
	await get_tree().create_timer(.9).timeout
	camera.screenShake(4, 0.5)
	var kokusenVfx = kokusenVfxScene.instantiate()
	kokusenVfx.global_position = global_position
	get_tree().current_scene.add_child(kokusenVfx)

func _on_kokusen_timer_timeout():
	_change_state(PlayerState.IDLE)
	

# ===============================
# SPIN ATTACK
# ===============================
func _try_spin():
	if current_state == PlayerState.SPINNING or current_state == PlayerState.SPINNING_STARTUP:
		return
	if energy<spinEnergyCost: return
	
	energy-=spinEnergyCost
	
	
	
	# Fase 1: STARTUP (parado)
	_change_state(PlayerState.SPINNING_STARTUP)
	spin_started = false
	spin_timer.start(spin_startup_duration)  # 0.6s parado

func _on_spin_timer_timeout():
	# Fase 2: SPINNING (se move normalmente)
	_change_state(PlayerState.SPINNING)
	defense = 2
	SPEED=SPINSPEED
	await get_tree().create_timer(0.18).timeout
	var spinVfx = spinVfxScene.instantiate()
	$texture.add_child(spinVfx)
	spinVfx.position = Vector2.ZERO
	spin_end_timer.start(spin_duration)  # 6s girando
	await get_tree().create_timer(6).timeout
	spinVfx.stop()
	spinVfx.queue_free()


func _on_spin_end_timer_timeout():
	# Fase 3: RECOVERY (parado de novo)
	_change_state(PlayerState.SPIN_END)
	defense = 0
	_animationTree.set("parameters/conditions/finishedSpin", true)
	SPEED-=150.0
	
	

	
	# Timer final de recovery
	var final_timer = get_tree().create_timer(spin_end_duration)  # 0.8s parado
	final_timer.timeout.connect(_on_spin_complete)

func _on_spin_complete():
	_animationTree.set("parameters/conditions/finishedSpin", false)
	_change_state(PlayerState.IDLE)
# ===============================
# STATE TRANSITIONS
# ===============================
func _change_state(new_state: PlayerState):
	var old_state = current_state
	current_state = new_state
	if old_state == PlayerState.DASHING and new_state != PlayerState.DASHING:
		particles.emitting = false
	# Zera o impulso do ataque ao sair do estado de ataque
	if old_state == PlayerState.ATTACKING and new_state != PlayerState.ATTACKING:
		move_velocity = Vector2.ZERO
	# Debug
	# print("State changed: %s -> %s" % [PlayerState.keys()[old_state], PlayerState.keys()[new_state]])

# ===============================
# VELOCITY UPDATE
# ===============================
func _update_velocity():
	match current_state:
		PlayerState.DASHING:
			velocity = dash_velocity
		PlayerState.KOKUSEN, PlayerState.SPINNING_STARTUP, PlayerState.SPIN_END, PlayerState.DEAD:
			velocity = Vector2.ZERO
		PlayerState.SPINNING:
			velocity = move_velocity + external_velocity  # SE MOVE!
		_:
			velocity = move_velocity + external_velocity
# ===============================
# ANIMATION
# ===============================
func _update_animation():
	
	match current_state:
		PlayerState.DEAD:
			freezeFrame(0.5, 3.0)
			_stateMachine.travel("death")
			await get_tree().create_timer(0.8).timeout
			
			#set_physics_process(false)
			set_process(false)
		
		PlayerState.DASHING:
			_stateMachine.travel("dash")
		
		PlayerState.SPINNING_STARTUP:
			if not spin_started:
				_stateMachine.travel("spinAttackStart")
				spin_started = true
		
		PlayerState.SPINNING:
			# Mantém a animação de spin
			pass
		
		PlayerState.SPIN_END:
			# Animação de recovery/finalização
			pass
		
		PlayerState.ATTACKING:
			pass
		PlayerState.KOKUSEN:
			_stateMachine.travel("kokusen")
		
		PlayerState.MOVING:
			if isRunning: _stateMachine.travel("run")
			else: _stateMachine.travel("walk")
		
		PlayerState.IDLE:
			_stateMachine.travel("idle")
			
		PlayerState.PARRYING:
			_stateMachine.travel("parry")
# ===============================
# KNOCKBACK & DAMAGE
# ===============================
func apply_knockback(from_position: Vector2, knockback_strength):
	var dir = (global_position - from_position).normalized()
	external_velocity = dir * knockback_strength
	
	


func updateHealthHUD(oldHealth: int, newHealth: int):
	if oldHealth == newHealth:
		return
	healthHudId += 1
	var id := healthHudId

	if healthTween:
		healthTween.kill()
	healthSprite.modulate = Color(2, 2, 2, 1)
	healthTween = create_tween()
	healthTween.tween_property(healthSprite, "modulate", healthColor, 0.1)

	if newHealth > oldHealth:
		for i in range(oldHealth + 1, newHealth + 1):
			healthSprite.frame = totalHealth - i
			await get_tree().create_timer(0.1).timeout
			if id != healthHudId: # chegou um valor mais novo
				return
	else:
		healthSprite.frame = totalHealth - newHealth

func updateEnergyHUD(oldEnergy: int, newEnergy: int):
	if oldEnergy == newEnergy:
		return
	energyHudId += 1
	var id := energyHudId

	if energyTween:
		energyTween.kill()
	energySprite.modulate = Color(2, 2, 2, 1)
	energyTween = create_tween()
	energyTween.tween_property(energySprite, "modulate", energyColor, 0.1)

	var step := 1 if newEnergy > oldEnergy else -1
	for i in range(oldEnergy + step, newEnergy + step, step):
		energySprite.frame = totalEnergy - i
		await get_tree().create_timer(0.05).timeout
		if id != energyHudId:
			return

func takeDamage(fromPosition: Vector2, knockback_strength: float, damage: int):
	if !canTakeDamage && !ignoreInvincible: return
	
	# PARRY: bloqueia o dano por completo (sem dano, sem knockback, sem invencibilidade)
	if current_state == PlayerState.PARRYING:
		_on_parry_success(fromPosition)
		return
	
	canTakeDamage=false
	invincible_timer.start(1.5)
	
	if defense >= damage:
		health += 0
	else:
		health -= damage - defense
		damage_effect.play()
		if damage <= 2:
			freezeFrame(0.5,0.1)
			camera.screenShake(8, 1)
		else:
			freezeFrame(0.1,0.2)
			camera.screenShake(15, 1.5)
	
	hitFlash()
	
	# Cancel dash on hit
	if current_state == PlayerState.DASHING:
		dash_timer.stop()
		dash_velocity = Vector2.ZERO
		_change_state(PlayerState.IDLE)
		is_dashing = false
	
	apply_knockback(fromPosition, knockback_strength)
	
	
	if health<=0:
		freezeFrame(0.3, 1.0)
		if is_dead == false:
			_die()
			
var deathMenuScene: PackedScene = preload("res://scenes/death_menu.tscn")
func _die():

	canTakeDamage = false
	canHeal = false
	await get_tree().create_timer(1).timeout
	_change_state(PlayerState.DEAD)
	await get_tree().create_timer(1).timeout
	whiteout()
	fade_out_audio("Master", 2.0, -40.0)
	is_dead = true
	await get_tree().create_timer(1).timeout
	
	if !get_tree().paused:
		openDeathMenu()
	
func openDeathMenu():
	var deathMenu = deathMenuScene.instantiate()
	
	var layer = CanvasLayer.new()
	layer.layer = 20
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(layer)
	layer.add_child(deathMenu)
	
	deathMenu.process_mode = Node.PROCESS_MODE_ALWAYS
	deathMenu.open()
func _on_invincible_timer_timeout():
	canTakeDamage=true
	
	
# ===============================
# COMBAT
# ===============================
func _on_attack_area_body_entered(body: Node2D) -> void:
	if  body.is_in_group("quebravel"):
		if current_state == PlayerState.KOKUSEN:
			body.takeDamage(5)
		if current_state == PlayerState.SPINNING:
			body.takeDamage(1)
		if current_state == PlayerState.ATTACKING:
			body.takeDamage(1)
		apply_knockback(body.global_position, 400)
	
	
	if body.is_in_group("enemy"):
		if current_state == PlayerState.KOKUSEN:
			body.takeDamage(30,600)
		if current_state == PlayerState.SPINNING:
			body.takeDamage(3,150)
		if current_state == PlayerState.ATTACKING:
			body.takeDamage(5,200)
		#attackCounter += 1
		if current_state == PlayerState.KOKUSEN:
			
			freezeFrame(0.1, 0.3)
			
			
		
		if current_state == PlayerState.ATTACKING && body.is_in_group("enemy"):
			if !body.isDead:
				energy = energy +1
				
		
		# Reseta o timer a cada acerto
		loseStreak.start(combo_window)
		var current_cooldown: float
		# Lógica do 3º hit
		if attackCounter == 3:
			current_cooldown = combo_attack_cooldown # Cooldown maior
			apply_knockback(body.global_position, 400)  # Knockback maior
			if !body.isDead: camera.screenShake(5, 0.5)  # Shake mais forte
			attackCounter = 0  # Reseta combo
		if attackCounter == 2:
			current_cooldown = base_attack_cooldown + 0.1  # Cooldown medio
			apply_knockback(body.global_position, 350)  # Knockback normal
			if !body.isDead: camera.screenShake(3, 0.3)
		else:
			current_cooldown = base_attack_cooldown  # Cooldown normal
			apply_knockback(body.global_position, 350)  # Knockback normal
			if !body.isDead: camera.screenShake(3, 0.3)
			
			
			
		attack_cooldown_timer.stop()
		attack_cooldown_timer.start(current_cooldown)
func _on_lose_streak_timer_timeout() -> void:
	if attackCounter > 0:
		print("Combo perdido! (tempo expirou)")
	attackCounter = 0

# ===============================
# EFFECTS
# ===============================
func hitFlash():
	sprite.self_modulate = Color(4, 4, 4, 3)
	await get_tree().create_timer(0.1).timeout
	sprite.self_modulate = originalColor


# ===============================
# SHOOTING
# ===============================
func shoot():
	var bullet = bulletNode.instantiate()
	bullet.position = global_position
	bullet.direction = (get_global_mouse_position() - global_position).normalized()
	get_tree().current_scene.call_deferred("add_child", bullet)

# Freeze frame
func freezeFrame(timeScale: float, time: float):
	Engine.time_scale=timeScale # slow motion
	#Engine.time_scale=0 freeze frame
	
	await get_tree().create_timer(time, true, false, true).timeout
	
	Engine.time_scale=1


func _on_animation_tree_animation_finished(anim_name: StringName) -> void:
	if "attack" in anim_name || "combo" in anim_name || "kick" in anim_name:
		if current_state == PlayerState.ATTACKING:
			_change_state(PlayerState.IDLE)
		
	pass # Replace with function body.


func whiteout(duration := 0.7):
	if is_dead == false:
		var layer = CanvasLayer.new()
		layer.add_to_group("whiteout_layer")
		layer.layer = 10 
		
		get_tree().root.add_child(layer)
	
		var rect = ColorRect.new()
		rect.color = Color(1, 1, 1, 0)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	
		layer.add_child(rect)
	
		# fade para branco
		var tween = create_tween()
		tween.tween_property(rect, "color", Color(1,1,1,1), duration)

func fade_out_whiteout(duration := 0.7) -> void:
	var layers = get_tree().get_nodes_in_group("whiteout_layer")
	for layer in layers:
		if not is_instance_valid(layer):
			continue
		var rect = layer.get_child(0) as ColorRect
		var tween = create_tween()
		tween.tween_property(rect, "color", Color(1,1,1,0), duration)
		await tween.finished
		layer.queue_free()

func force_idle():
	if current_state == PlayerState.DEAD:
		return
	
	# Para os timers que mudam de estado
	dash_timer.stop()
	attack_cooldown_timer.stop()
	kokusen_timer.stop()
	spin_timer.stop()
	spin_end_timer.stop()
	heal_timer.stop()
	parry_timer.stop()
	loseStreak.stop()
	
	# Reseta flags
	is_dashing = false
	canDash = true
	canAttack = true
	canHeal = true
	canParry = true
	attackCounter = 0
	spin_started = false
	defense = 0
	SPEED = WALKSPEED
	parriedEnemy = false
	parryBox.set_deferred("disabled", true)
	particles.emitting = false
	_animationTree.set("parameters/conditions/finishedSpin", false)
	
	# Reseta movimento e estado
	move_velocity = Vector2.ZERO
	external_velocity = Vector2.ZERO
	dash_velocity = Vector2.ZERO
	_change_state(PlayerState.IDLE)
	_stateMachine.travel("idle")
func addGhost():
	var ghost = ghost_node.instantiate()
	ghost.global_position = global_position + Vector2(0,-11)
	ghost.setframe(sprite.frame)
	get_tree().current_scene.add_child(ghost)
	


func _on_ghost_timer_timeout() -> void:
	addGhost()


# Mantido para não quebrar a conexão do sinal na cena.
# O bloqueio do dano agora é feito direto no takeDamage().
func _on_parry_box_body_entered(body: Node2D) -> void:
	if body.is_in_group("enemy"):
		parriedEnemy = true
