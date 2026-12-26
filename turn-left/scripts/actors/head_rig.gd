class_name HeadRig
extends SkeletonModifier3D
## Живое лицо поверх анимации: губы по огибающей голоса, моргание, взгляд на цель, дрожь.

var who := ""
var target: Node3D                 ## на что смотрит
var look_weight := 1.0
var shiver := 0.0                  ## дрожь (страх, холод)
var hide_head := false             ## сцена 10
var limp := 0.0                    ## опущенная голова (плач)
var car_legs := 0.0                ## поза в машине: колени выше
var asleep := false
var leg_up := 0.0                  ## согнутая нога (Жасур под деревом)
var hands: Array = [null, null]    ## цели для левой и правой кисти (Node3D) — руль, чужая голова
var hands_w := 0.0
var elbow := Vector3(1.0, -1.1, -0.35)    ## куда смотрят локти
var hands_turn := false            ## кисть повёрнута так же, как цель (рукоять в кулаке)
var grip := 0.0                    ## сжатые пальцы
var jaw_axis := Vector3(0, 0, 1)
var jaw_open := 0.30
var _jaw := -1
var _lids: Array[int] = []
var _neck := -1
var _head := -1
var _spine := -1
var _legs: Array[int] = []
var _arms: Array = []
var _fingers: Array[int] = []
var _blink := 2.0
var _w := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _m := 0.0
var _t := randf() * 10.0


func setup() -> void:
	var s := get_skeleton()
	_jaw = s.find_bone("Bip01 MJaw")
	_neck = s.find_bone("Bip01 Neck")
	_head = s.find_bone("Bip01 Head")
	_spine = s.find_bone("Bip01 Spine2")
	for n in ["Bip01 REyeBlinkTop", "Bip01 LEyeBlinkTop"]:
		var i := s.find_bone(n)
		if i >= 0:
			_lids.append(i)
	for n in ["Bip01 L Thigh", "Bip01 R Thigh", "Bip01 L Calf", "Bip01 R Calf"]:
		_legs.append(s.find_bone(n))
	for i in s.get_bone_count():
		var bn := s.get_bone_name(i)
		if bn.contains("Finger") and not bn.contains("Finger0"):
			_fingers.append(i)
	for q in ["L", "R"]:
		_arms.append([s.find_bone("Bip01 %s UpperArm" % q), s.find_bone("Bip01 %s Forearm" % q), s.find_bone("Bip01 %s Hand" % q)])


func _process_modification_with_delta(dt: float) -> void:
	var s := get_skeleton()
	if s == null or _head < 0:
		return
	_t += dt
	# взгляд
	var want := look_weight if is_instance_valid(target) else 0.0
	if want > 0.0:
		var hp := s.global_transform * s.get_bone_global_pose(_head).origin
		var l := s.global_transform.basis.inverse() * (target.global_position - hp)
		var yaw := atan2(l.x, l.z)
		var pitch := atan2(l.y, Vector2(l.x, l.z).length())
		if absf(yaw) > 1.75:
			want = 0.0
		else:
			_yaw = lerp_angle(_yaw, clampf(yaw, -1.15, 1.15), 1.0 - exp(-dt * 5.0))
			_pitch = lerpf(_pitch, clampf(pitch, -0.55, 0.45), 1.0 - exp(-dt * 5.0))
	_w = move_toward(_w, want, dt * 1.6)
	if _w > 0.001:
		_turn(s, _neck, _yaw * 0.4 * _w, _pitch * 0.35 * _w)
		_turn(s, _head, _yaw * 0.55 * _w, _pitch * 0.55 * _w)
	if limp > 0.0:
		_turn(s, _neck, 0.0, -0.3 * limp)
		_turn(s, _head, 0.0, -0.35 * limp)
	if shiver > 0.0:
		var a := sin(_t * 31.0) * sin(_t * 3.7) * 0.022 * shiver
		_turn(s, _spine, a, sin(_t * 27.0) * 0.014 * shiver)
		_turn(s, _head, -a * 1.4, 0.0)
	if car_legs > 0.0:
		for i in 2:
			_pitch_bone(s, _legs[i], -0.24 * car_legs)
			_pitch_bone(s, _legs[i + 2], -0.3 * car_legs)
	if leg_up > 0.0:
		_pitch_bone(s, _legs[0], -0.95 * leg_up)
		_pitch_bone(s, _legs[2], 0.75 * leg_up)
	if hands_w > 0.0:
		for i in 2:
			if is_instance_valid(hands[i]):
				_reach(s, _arms[i], (s.global_transform.affine_inverse() * (hands[i] as Node3D).global_position), elbow * Vector3(1.0 if i == 0 else -1.0, 1.0, 1.0))
				if hands_turn:
					_grasp(s, _arms[i], s.global_transform.basis.inverse() * (hands[i] as Node3D).global_basis)
	if grip > 0.0:
		for i in _fingers:
			s.set_bone_pose_rotation(i, s.get_bone_pose_rotation(i) * Quaternion(Vector3(0, 0, 1), 0.72 * grip))
	# губы
	_m = lerpf(_m, Dialogue.mouth(who) if who != "" else 0.0, 1.0 - exp(-dt * 24.0))
	if _jaw >= 0 and _m > 0.01:
		s.set_bone_pose_rotation(_jaw, s.get_bone_pose_rotation(_jaw) * Quaternion(jaw_axis, _m * jaw_open))
	# веки
	_blink -= dt
	if _blink < 0.0:
		_blink = randf_range(1.6, 5.2)
	var b := 1.0 if asleep else clampf(1.0 - absf(_blink - 0.09) / 0.09, 0.0, 1.0) if asleep or _blink < 0.18 else 0.0
	if b > 0.0:
		for i in _lids:
			s.set_bone_pose_rotation(i, s.get_bone_pose_rotation(i) * Quaternion(jaw_axis, b * 0.5))
	if hide_head:
		s.set_bone_pose_scale(_head, Vector3(0.001, 0.001, 0.001))


func _turn(s: Skeleton3D, bone: int, yaw: float, pitch: float) -> void:
	var g := s.get_bone_global_pose(bone)
	var q := Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, -pitch)
	var nb := Basis(q) * g.basis
	var par := s.get_bone_global_pose(s.get_bone_parent(bone)).basis
	s.set_bone_pose_rotation(bone, (par.inverse() * nb).get_rotation_quaternion())


func _pitch_bone(s: Skeleton3D, bone: int, a: float) -> void:
	if bone >= 0:
		_turn(s, bone, 0.0, -a)


## Двухкостная обратная кинематика: кисть тянется к точке t (в координатах скелета), локоть уходит к pole.
func _reach(s: Skeleton3D, a: Array, t: Vector3, pole: Vector3) -> void:
	var pa := s.get_bone_global_pose(a[0]).origin
	var pb := s.get_bone_global_pose(a[1]).origin
	var pc := s.get_bone_global_pose(a[2]).origin
	var l1 := pa.distance_to(pb)
	var l2 := pb.distance_to(pc)
	t = pc.lerp(t, hands_w)
	var d := clampf(pa.distance_to(t), 0.08, l1 + l2 - 0.01)
	var dir := (t - pa).normalized()
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var side := (pole - dir * pole.dot(dir)).normalized()
	var nb := pa + dir * ca * l1 + side * sqrt(1.0 - ca * ca) * l1
	_swing(s, a[0], pb - pa, nb - pa)
	pb = s.get_bone_global_pose(a[1]).origin
	pc = s.get_bone_global_pose(a[2]).origin
	_swing(s, a[1], pc - pb, pa + dir * d - pb)


## Кисть принимает поворот цели, а предплечье докручивается вслед, чтобы рукав не перекрутило.
func _grasp(s: Skeleton3D, a: Array, want: Basis) -> void:
	var arm := s.get_bone_global_pose(a[1])
	var hand := s.get_bone_global_pose(a[2])
	var q := (want * hand.basis.inverse()).get_rotation_quaternion()
	var axis := (hand.origin - arm.origin).normalized()
	var twist := wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w), -PI, PI)
	var par := s.get_bone_global_pose(a[0]).basis
	s.set_bone_pose_rotation(a[1], (par.inverse() * Basis(axis, twist * 0.85) * arm.basis).get_rotation_quaternion())
	s.set_bone_pose_rotation(a[2], (s.get_bone_global_pose(a[1]).basis.inverse() * want).get_rotation_quaternion())


func _swing(s: Skeleton3D, bone: int, from: Vector3, to: Vector3) -> void:
	var g := s.get_bone_global_pose(bone)
	var par := s.get_bone_global_pose(s.get_bone_parent(bone)).basis
	s.set_bone_pose_rotation(bone, (par.inverse() * Basis(Quaternion(from.normalized(), to.normalized())) * g.basis).get_rotation_quaternion())
