extends RigidBody3D

signal struck(body: CollisionObject3D, point: Vector3, normal: Vector3, strength: float)


func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 8


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var strongest := 0.43
	var index := -1
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as CollisionObject3D
		if other==null or other.collision_layer!=4:
			continue
		var relative := state.get_contact_local_velocity_at_position(i)-state.get_contact_collider_velocity_at_position(i)
		var approach := absf(relative.dot(state.get_contact_local_normal(i)))
		var speed := maxf(approach,state.get_contact_impulse(i).length()*state.inverse_mass)
		if speed>strongest:
			strongest = speed
			index = i
	if index<0:
		return
	var point := state.get_contact_local_position(index)
	var normal := state.get_contact_local_normal(index).normalized()
	if normal.dot(point-state.transform.origin)<0.0:
		normal = -normal
	struck.emit(self,point,normal,strongest)
