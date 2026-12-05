extends RefCounted

const SIZE := 160


static func masonry() -> ImageTexture:
	var image := Image.create_empty(SIZE,SIZE,false,Image.FORMAT_RGBA8)
	var noise := grit(624)
	for y in SIZE:
		for x in SIZE:
			var uv := coordinate(x,y)
			var raw := noise.get_noise_2d(x,y)
			var radius := uv.length()
			var angle := uv.angle()
			var edge := radius+raw*0.11+sin(angle*7.0)*0.055+cos(angle*11.0)*0.037
			var crater := 1.0-smoothstep(0.36,0.49,edge)
			var lip := smoothstep(0.34,0.42,edge)*(1.0-smoothstep(0.46,0.56,edge))
			var fan := angle/TAU*9.0+sin(radius*24.0)*0.045+raw*0.10
			var ray := 1.0-smoothstep(0.010,0.038,absf(fan-roundf(fan)))
			var crack_end := 0.68+0.30*(sin(roundf(fan)*19.3)*0.5+0.5)
			ray *= smoothstep(0.36,0.49,radius)*(1.0-smoothstep(crack_end-0.18,crack_end,radius))
			var dark := Color("#554d3e").lerp(Color("#9b9383"),clampf(0.56+raw*0.9,0.0,1.0))
			var color := dark.lerp(Color("#daceb5"),lip*0.90)
			var alpha := clampf(crater*(0.64+raw*0.29)+lip*0.55+ray*0.79,0.0,0.96)
			image.set_pixel(x,y,Color(color,alpha))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func steel() -> Array[ImageTexture]:
	var paint := Image.create_empty(SIZE,SIZE,false,Image.FORMAT_RGBA8)
	var normals := Image.create_empty(SIZE,SIZE,false,Image.FORMAT_RGB8)
	var noise := grit(531)
	for y in SIZE:
		for x in SIZE:
			var uv := coordinate(x,y)
			var raw := noise.get_noise_2d(x,y)
			var radius := Vector2(uv.x,uv.y*1.16).length()
			var fold := absf(uv.y+0.27*uv.x+0.13*sin(uv.x*7.0))
			var scratch := 1.0-smoothstep(0.012,0.035,fold+raw*0.041)
			scratch *= 1.0-smoothstep(0.33,0.50,absf(uv.x))
			var shade := smoothstep(0.03,0.65,radius)*0.31+0.13
			shade += (0.08 if uv.y<0.0 else -0.05)*exp(-pow((radius-0.57)/0.16,2))
			var color := Color(shade,shade*1.02,shade*1.04).lerp(Color("#ded3b8"),scratch*0.75)
			var mask := 1.0-smoothstep(0.70,0.99,radius+raw*0.035)
			paint.set_pixel(x,y,Color(color,mask*0.91))
			const D := 0.013
			var dx := (crease(uv+Vector2(D,0))-crease(uv-Vector2(D,0)))/(2.0*D)
			var dy := (crease(uv+Vector2(0,D))-crease(uv-Vector2(0,D)))/(2.0*D)
			var normal := Vector3(-dx,dy,1.0).normalized()*0.5+Vector3.ONE*0.5
			normals.set_pixel(x,y,Color(normal.x,normal.y,normal.z))
	paint.generate_mipmaps()
	normals.generate_mipmaps(true)
	return [ImageTexture.create_from_image(paint),ImageTexture.create_from_image(normals)]


static func crease(uv: Vector2) -> float:
	var r := Vector2(uv.x,uv.y*1.16).length()
	var side := uv.y+0.27*uv.x+0.13*sin(uv.x*7.0)
	var bowl := -0.22*exp(-r*r*6.0)
	var buckled := 0.066*exp(-pow((side-0.088)/0.11,2))*exp(-uv.x*uv.x*5.0)
	var rim := 0.071*exp(-pow((r-0.61)/0.14,2))*(0.71+0.29*cos(uv.angle()*3.0))
	return (bowl+buckled+rim)*(1.0-smoothstep(0.75,1.0,r))


static func coordinate(x: int, y: int) -> Vector2:
	return Vector2(x+0.5,y+0.5)/float(SIZE)*2.0-Vector2.ONE


static func grit(seed: int) -> FastNoiseLite:
	var result := FastNoiseLite.new()
	result.seed = seed
	result.frequency = 0.18
	result.fractal_octaves = 3
	return result
