extends "res://enemies/baseBoss/meleeAttack.gd"


# Nome de UMA das animações de ataque no AnimationPlayer
var attackAnimName := "attackDown"

enum juizAttacks {
	MELEE,
	SPIN
}

const COMBOS = [
	["attack", "spinAttack"],
	["spinAttack", "attack"],
	["attack", "attack", "spinAttack"],
]

# Ajuste para a duração real de cada animação (veja no AnimationPlayer)
@export var attackDuration := 0.6
@export var spinDuration := 0.5
# Pausa para mirar antes de cada golpe
@export var windupTime := 0.2

#limite de combos antes de cansar
@onready var combosenergy = 5

var comboId := 0 # serve para cancelar um combo interrompido

func enter():
	super.enter()
	owner.isAttacking = true
	comboId += 1
	runCombo(comboId)

func exit():
	super.exit()
	comboId += 1
	owner.isAttacking = false
	owner.cannotTakeKnockback = false

# A saída deste estado é decidida só pelo combo
func transition():
	pass

func runCombo(id: int):
	for attackName in COMBOS.pick_random():
		await wait(windupTime)
		if id != comboId or owner.isDead:
			return

		var aim: Vector2 = (player.global_position - owner.global_position).normalized()
		owner.direction = aim
		owner.target_direction = aim

		var fallback := attackDuration
		if attackName == "spinAttack":
			fallback = spinDuration
			spinAttack()
		else:
			currentAttack = juizAttacks.MELEE
			owner.animationTree["parameters/attack/blend_position"] = aim

		await playAndWait(attackName, fallback)
		if id != comboId or owner.isDead:
			return

		# Acabou o golpe: volta para o walk na hora
		owner.cannotTakeKnockback = false
		owner.knockback_velocity = Vector2.ZERO
		var energyloss = randi()%2
		combosenergy -= energyloss
		if combosenergy <= 0:
			owner.stateMachine.start("idle")
			await get_tree().create_timer(3.5).timeout
			combosenergy = 5
		else:
			owner.stateMachine.start("walk")

	finishCombo()

func playAndWait(animName: String, fallback: float):
	owner.stateMachine.start(animName)
	var length := fallback

	if animName == "attack":
		# BlendSpace: pega a duração real no AnimationPlayer
		length = owner.animationPlayer.get_animation(attackAnimName).length
	else:
		await get_tree().process_frame
		await get_tree().process_frame
		var current: float = owner.stateMachine.get_current_length()
		if current > 0.0:
			length = current

	print(animName, " dura ", length) # apague depois de testar
	await wait(length)
func wait(time: float):
	await get_tree().create_timer(time, false).timeout

func finishCombo():
	owner.isAttacking = false
	owner.cannotTakeKnockback = false
	owner.stateMachine.start("walk")
	owner.speed = owner.slowSpeed
	owner.onAttackCooldown = true
	startAttackCooldown()
	cooldownAttackTimer.start()
	get_parent().change_state("follow")
func attackPlayer():
	var knockback_strength = 400.0 if currentAttack == juizAttacks.SPIN else 100.0
	player.takeDamage(owner.position, knockback_strength, 2)

func _on_attack_area_body_entered(body: Node2D):
	if body.is_in_group("quebravel"):
		body.takeDamage(3)
	if body.is_in_group("character"):
		body.takeDamage(owner.position, 300.0, 2)

func spinAttack():
	currentAttack = juizAttacks.SPIN
	owner.cannotTakeKnockback = true
	owner.knockback_velocity = owner.target_direction * 650
