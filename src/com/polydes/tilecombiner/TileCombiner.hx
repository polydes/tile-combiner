package com.polydes.tilecombiner;

import box2D.collision.shapes.B2PolygonShape;
import box2D.common.math.B2Math;
import com.stencyl.behavior.BehaviorInstance;
import com.stencyl.io.ShapeReader;
import com.stencyl.models.scene.layers.RegularLayer;
import com.stencyl.models.scene.Layer;
import com.stencyl.models.Actor;
import com.stencyl.models.GameModel;
import com.stencyl.utils.Utils;
import com.stencyl.Engine;
import haxe.ds.HashMap;
import haxe.Int64;
import openfl.geom.Point;

class TileCombiner
{
	public static function run()
	{
		if(!Engine.NO_PHYSICS)
		{
			var terrainList = Engine.engine.getGroup(GameModel.TERRAIN_ID).list;
			var terrainIndex = terrainList.length;
			while(--terrainIndex >= 0)
			{
				var actor = terrainList[terrainIndex];
				if(actor.name == "Terrain")
					actor.destroy();
				terrainList.splice(terrainIndex, 1);
			}
			for(dynamicTile in Engine.engine.dynamicTiles)
			{
				dynamicTile.destroy();
			}
			Engine.engine.dynamicTiles.clear();

			var wireframesRaw = new SceneTileCombiner().processScene(Engine.engine);

			//trace(wireframesRaw);

			for(wireframeRaw in wireframesRaw)
			{
				var wireframeX:Float = B2Math.MAX_VALUE;
				var wireframeY:Float = B2Math.MAX_VALUE;
				var points = [for(v in cast(wireframeRaw, IPoly).getVertices()) new Point(v.x, v.y)];
				
				for(p in points)
				{
					if(p.x < wireframeX) wireframeX = p.x;
					if(p.y < wireframeY) wireframeY = p.y;
				}
				for(p in points)
				{
					p.x -= wireframeX;
					p.y -= wireframeY;
				}

				var shapeData:Map<Int,Dynamic> = ShapeReader.createPolygon("MbsWireframe", points);
				var wireframeShape = shapeData.get(0);
				var wireframeWidth = shapeData.get(1);
				var wireframeHeight = shapeData.get(2);

				var a = new Actor
				(
					Engine.engine, 
					Utils.INTEGER_MAX,
					GameModel.TERRAIN_ID,
					wireframeX,
					wireframeY,
					-1, 
					Std.int(wireframeWidth), 
					Std.int(wireframeHeight), 
					null, 
					new Map<String,BehaviorInstance>(),
					null,
					null, 
					false, 
					true, 
					false,
					false, 
					wireframeShape
				);
			
				a.name = "Terrain";
				a.typeID = -1;
				a.visible = false;
				
				terrainList.push(a);
			}
		}
	}
}

class SceneTileCombiner
{
	public var tileCombinationsMap:Map<String, Array<Array<Array<TileShapeCombination>>>> = [];
	public var tileShapesMap:Map<String, Array<TileShape>> = [];
	
	public static final BORDER_UP = 0x01;
	public static final BORDER_DOWN = 0x02;
	public static final BORDER_LEFT = 0x04;
	public static final BORDER_RIGHT = 0x08;

	public function new()
	{
		
	}

	public function tscKey(width:Int, height:Int):String
	{
		return width + "x" + height;
	}

	public function highestID(iter:Iterator<Int>):Int
	{
		var ID = -1;
		
		for(id in iter)
		{
			ID = Std.int(Math.max(ID, id));
		}
		
		return ID;
	}
	
	public function prepareTileCombiner(width:Int, height:Int):Void
	{
		var shapes = GameModel.get().shapes;
		
		var high = highestID(shapes.keys());
		
		var tileCombinations:Array<Array<Array<TileShapeCombination>>> = [
			for(i in 0...high+1) [
				for(j in 0...high+1) [
					for(k in 0...BORDER_RIGHT+1) null
		]]];
		var tileShapes:Array<TileShape> = [for(i in 0...high+1) null];
		tileCombinationsMap.set(tscKey(width, height), tileCombinations);
		tileShapesMap.set(tscKey(width, height), tileShapes);
		
		for(shapeID => shapeEntry in shapes)
		{
			tileShapes[shapeID] = new TileShape(shapeEntry, width, height);
		}
		
		for(s1key in shapes.keys())
		{
			for(s2key in shapes.keys())
			{
				var ts1 = tileShapes[s1key];
				var ts2 = tileShapes[s2key];
				
				tileCombinations[s1key][s2key][BORDER_UP] = new TileShapeCombination(ts1, ts2, BORDER_UP);
				tileCombinations[s1key][s2key][BORDER_DOWN] = new TileShapeCombination(ts1, ts2, BORDER_DOWN);
				tileCombinations[s1key][s2key][BORDER_LEFT] = new TileShapeCombination(ts1, ts2, BORDER_LEFT);
				tileCombinations[s1key][s2key][BORDER_RIGHT] = new TileShapeCombination(ts1, ts2, BORDER_RIGHT);
			}
		}
	}
	
	public function processScene(engine:Engine):Array<BaseShape>
	{
		var scene = engine.scene;

		var tw = scene.tileWidth;
		var th = scene.tileHeight;
		if(!tileCombinationsMap.exists(tscKey(tw, th)))
			prepareTileCombiner(tw, th);
		
		var tileCombinations = tileCombinationsMap.get(tscKey(tw, th));
		var tileShapes = tileShapesMap.get(tscKey(tw, th));
		
		var widthInTiles = Std.int(scene.sceneWidth / tw);
		var heightInTiles = Std.int(scene.sceneHeight / th);
		
		var tiles = [for(i in 0...heightInTiles) [for(j in 0...widthInTiles) -1]];
		
		var tileCount = 0;
		
		for(i in 0...engine.master.numChildren)
		{
			var l:RegularLayer = cast(engine.master.getChildAt(i), RegularLayer);

			if(!(l is Layer))
				continue;
			
			var tl = cast(l, Layer).tiles;

			@:privateAccess
			if(tl.noTiles)
				continue;
			
			for(x in 0...widthInTiles)
			{
				for(y in 0...heightInTiles)
				{
					var t = tl.getTileAt(y, x);

					if(t != null && t.collisionID != -1)
					{
						if(tiles[y][x] == -1)
							++tileCount;
						tiles[y][x] = t.collisionID;
					}
				}
			}
		}
		
		var graph = new TileEdgeGraph();
		
		for(x in 0...widthInTiles)
		{
			for(y in 0...heightInTiles)
			{
				if(tiles[y][x] == -1)
				{
					continue;
				}
				
				var ts = tileShapes[tiles[y][x]];
				var bordersToCheck = 0x00;
				
				for(i in 0...ts.points.length)
				{
					var nextIndex = i + 1;
					if(nextIndex == ts.points.length) nextIndex = 0;
					
					var p = ts.points[i];
					var pNext = ts.points[nextIndex];
					
					var edgeHandled = false;
					
					var border = (p.border & pNext.border);
					if(border != 0x00)
					{
						//If this point is touching a tile border, check possible combinations.
						var combined:TileShapeCombination = null;
						if((border & BORDER_UP) > 0)
						{
							if(y > 0 && tiles[y-1][x] != -1)
								combined = tileCombinations[tiles[y][x]][tiles[y-1][x]][BORDER_UP];
							if(combined != null && combined.combines)
							{
								edgeHandled = true;
								//ignore these, some other tile will pick it up in its down combinations.
							}
						}
						else if((border & BORDER_DOWN) > 0)
						{
							if(y < heightInTiles - 1 && tiles[y+1][x] != -1)
								combined = tileCombinations[tiles[y][x]][tiles[y+1][x]][BORDER_DOWN];
							if(combined != null && combined.combines)
							{
								bordersToCheck |= border;
								edgeHandled = true;
							}
						}
						else if((border & BORDER_LEFT) > 0)
						{
							if(x > 0 && tiles[y][x-1] != -1)
								combined = tileCombinations[tiles[y][x]][tiles[y][x-1]][BORDER_LEFT];
							if(combined != null && combined.combines)
							{
								bordersToCheck |= border;
								edgeHandled = true;
							}
						}
						else if((border & BORDER_RIGHT) > 0)
						{
							if(x < widthInTiles - 1 && tiles[y][x+1] != -1)
								combined = tileCombinations[tiles[y][x]][tiles[y][x+1]][BORDER_RIGHT];
							if(combined != null && combined.combines)
							{
								//ignore these, some other tile will pick it up in its left combinations.
								edgeHandled = true;
							}
						}
					}
					
					if(!edgeHandled)
					{
						var v = new Vec2((x + p.x) * tw, (y + p.y) * th);
						
						p = ts.points[nextIndex];
						var vNext = new Vec2((x + p.x) * tw, (y + p.y) * th);
						
						graph.addPoint(v, vNext);
					}
				}
				
				if(bordersToCheck > 0)
				{
					if((bordersToCheck & BORDER_DOWN) > 0)
					{
						var combined = tileCombinations[tiles[y][x]][tiles[y+1][x]][BORDER_DOWN];
						for(i in 0...combined.points.length)
						{
							var j = i + 1;
							if(j == combined.points.length)
								j = 0;
							
							if(combined.points[i].y == 1 && combined.points[j].y == 1)
							{
								var p = combined.points[i];
								var v = new Vec2((x + p.x) * tw, (y + p.y) * th);
								
								p = combined.points[j];
								var vNext = new Vec2((x + p.x) * tw, (y + p.y) * th);
								
								graph.addPoint(v, vNext);
							}
						}		
					}
					if((bordersToCheck & BORDER_LEFT) > 0)
					{
						var combined = tileCombinations[tiles[y][x]][tiles[y][x-1]][BORDER_LEFT];
						for(i in 0...combined.points.length)
						{
							var j = i + 1;
							if(j == combined.points.length)
								j = 0;
							
							if(combined.points[i].x == 0 && combined.points[j].x == 0)
							{
								var p = combined.points[i];
								var v = new Vec2((x + p.x) * tw, (y + p.y) * th);
								
								p = combined.points[j];
								var vNext = new Vec2((x + p.x) * tw, (y + p.y) * th);
								
								graph.addPoint(v, vNext);
							}
						}
					}
				}
			}
		}
		
		var allCombined:Array<BaseShape> = [];
		
		//graph.draw(model.getModel(), tiles);
		
		while(!graph.isEmpty())
		{
			var ZERO = new Vec2();
			
			var graphPoints:Iterator<Vec2> = graph.keys();
			var initialPoint = graphPoints.next();
			
			var lastPoint = initialPoint;
			var currentPoint = graph.takeNextPoint(ZERO, initialPoint);
			var nextPoint;

			if(currentPoint == null) break; //error recovery
			
			var newPolygon = new IPoly();
			newPolygon.setAllowDuplicatePoints(true);
			newPolygon.addPoint(initialPoint.x, initialPoint.y);
			
			while(!currentPoint.equals(initialPoint))
			{
				newPolygon.addPoint(currentPoint.x, currentPoint.y);
				nextPoint = graph.takeNextPoint(lastPoint, currentPoint);
				if(nextPoint == null) break; //error recovery
				lastPoint = currentPoint;
				currentPoint = nextPoint;
			}
			if(!currentPoint.equals(initialPoint)) break; //error recovery

			allCombined.push(newPolygon.prune(true));
		}

		return allCombined;
	}
}

/**
 * Like a linked list, but geometric and elements are placed randomly, so uses a map.
 * Following the graph from key -> value = next key -> value should eventually take
 * you back to the first key.
 * 
 * If multiple points occupy the same key, use a Vec2[] as the value. The edge with
 * the smallest angle should be the correct choice when such a point is found during
 * traversal.
 * 
 * If there are un-traversed points at the end of a cycle, that means there are
 * more polygons to create.
 */
class TileEdgeGraph
{
	var graph:HashMap<Vec2, Any>;
	var graphSize:Int;
	var firstTake = false;

	public function new()
	{
		graph = new HashMap<Vec2, Any>();
		graphSize = 0;
	}

	public function addPoint(key:Vec2, value:Vec2):Void
	{
		//trace('addPoint($key, $value)');

		if(graph.exists(key))
		{
			var o:Any = graph.get(key);
			var values:Array<Vec2> = null;
			
			if(o is Vec2)
				values = [(o:Vec2), value];
			else
			{
				values = (o:Array<Vec2>);
				values.push(value);
			}
			
			graph.set(key, values);
		}
		else
		{
			graph.set(key, value);
			++graphSize;
		}
	}
	
	public function takeNextPoint(lastPoint:Vec2, currentPoint:Vec2):Vec2
	{
		/*if(!firstTake)
		{
			firstTake = true;
			trace('=== START GRAPH ===');
			for(k => v in graph)
			{
				trace('$k => $v');
			}
			trace('=== END GRAPH ===');
		}*/

		//trace('takeNextPoint($lastPoint, $currentPoint)');

		var value:Any = graph.get(currentPoint);
		graph.remove(currentPoint);

		if(value == null)
		{
			trace('ERROR: $currentPoint not connected in tile edge graph.');
			return null;
		}
		if(value is Vec2)
		{
			--graphSize;
			return (value:Vec2);
		}
		else
		{
			var smallestAngle = 2 * Math.PI;
			var smallestIndex = -1;
			var a1 = angle(lastPoint, currentPoint) + Math.PI;
			if(a1 > 2 * Math.PI) a1 -= 2 * Math.PI;
			
			var values = (value:Array<Vec2>);
			for(i in 0...values.length)
			{
				var a2 = angle(currentPoint, values[i]) - a1;
				if(a2 < 0) a2 += 2 * Math.PI;
				if(a2 < smallestAngle)
				{
					smallestAngle = a2;
					smallestIndex = i;
				}
			}
			
			var toReturn = values[smallestIndex];
			values.splice(smallestIndex, 1);
			if(values.length == 1)
				graph.set(currentPoint, values[0]);
			else
				graph.set(currentPoint, values);
			
			return toReturn;
		}
	}
	
	private static function angle(a:Vec2, b:Vec2):Float
	{
		var result = Math.atan2(b.y - a.y, b.x - a.x);
		if(result < 0)
			result += 2 * Math.PI;
		return result;
	}
	
	public function isEmpty():Bool
	{
		return graphSize == 0;
	}
	
	public function keys():Iterator<Vec2>
	{
		return graph.keys();
	}
}

class TileShape
{
	public final points:Array<TileShapePoint>;
	
	public function new(shape:B2PolygonShape, tw:Int, th:Int)
	{
		points = [for(i in 0...shape.getVertexCount()) null];
		var vec2vertices = [for(v in shape.getVertices()) new Vec2(v.x, v.y)];

		for(i in 0...points.length)
		{
			var next = i + 1;
			if(next == points.length)
				next = 0;
			var prev = i - 1;
			if(prev == -1)
				prev = points.length - 1;
			
			var v = vec2vertices[i];
			
			//make a copy that's rounded to the pixel grid.
			v = new Vec2(v.x / 3.1, v.y / 3.1); //why?? counteracting multiplication in GameModel.readShapes()
			v.x = Math.round(v.x * tw) / tw;
			v.y = Math.round(v.y * th) / th;

			var border:Int = getBorder(v);
			
			var solid:Bool =
				border != 0x00 &&
				(border & getBorder(vec2vertices[prev])) != 0x00 &&
				(border & getBorder(vec2vertices[next])) != 0x00;
			
			points[i] = new TileShapePoint(v.x, v.y, border, solid);
		}
	}
	
	public static function getBorder(v:Vec2):Int
	{
		var border = 0x00;
		
		if(v.x == 0) border |= SceneTileCombiner.BORDER_LEFT;
		if(v.x == 1) border |= SceneTileCombiner.BORDER_RIGHT;
		if(v.y == 0) border |= SceneTileCombiner.BORDER_UP;
		if(v.y == 1) border |= SceneTileCombiner.BORDER_DOWN;
		
		return border;
	}
}

class TileShapeCombination
{
	public final shape1:TileShape;
	public final shape2:TileShape;
	public final direction:Int;
	
	public final combines:Bool;
	public final points:Array<Vec2>;
	public final asShape1Points:Array<Int>;
	public final asShape2Points:Array<Int>;
	
	public function new(shape1:TileShape, shape2:TileShape, direction:Int)
	{
		this.shape1 = shape1;
		this.shape2 = shape2;
		this.direction = direction;
		
		var dx:Int = 0;
		var dy:Int = 0;
		if((direction & SceneTileCombiner.BORDER_UP) > 0)
			dy = -1;
		if((direction & SceneTileCombiner.BORDER_DOWN) > 0)
			dy = 1;
		if((direction & SceneTileCombiner.BORDER_LEFT) > 0)
			dx = -1;
		if((direction & SceneTileCombiner.BORDER_RIGHT) > 0)
			dx = 1;
		
		var poly1 = convertShape(shape1, 0, 0);
		var poly2 = convertShape(shape2, dx, dy);
		combines = Combiner.canCombine(poly1, poly2);
		if(combines)
		{
			var combined:IPoly = cast Combiner.combine(poly1, poly2)[0];
			
			points = combined.getVertices();
			asShape1Points = [for(i in 0...points.length) 0];
			asShape2Points = [for(i in 0...points.length) 0];
			for(i in 0...points.length)
			{
				var x = points[i].x;
				var y = points[i].y;
				if(poly1.includes(x, y))
					asShape1Points[i] = poly1.indexOf(x, y);
				else
					asShape1Points[i] = -1;
				if(poly2.includes(x, y))
					asShape2Points[i] = poly2.indexOf(x, y);
				else
					asShape2Points[i] = -1;
			}
		}
		else
		{
			points = null;
			asShape1Points = null;
			asShape2Points = null;
		}
	}
	
	private static function convertShape(shape:TileShape, dx:Float, dy:Float):IPoly
	{
		return new IPoly([for(i in 0...shape.points.length)
			new Vec2(shape.points[i].x + dx, shape.points[i].y + dy)
		]);
	}
}

class TileShapePoint
{
	/** The position of this point, [0-1]. */
	public final x:Float;
	public final y:Float;
	
	/** A bitmask of directions whose border this point touches, or 0. */
	public final border:Int;
	
	/** This point is "solid" if it's a corner point and has a 90 degree angle. */
	public final solid:Bool;
	
	public function new(x:Float, y:Float, border:Int, solid:Bool)
	{
		this.x = x;
		this.y = y;
		this.border = border;
		this.solid = solid;
	}
}

/**
 * A set of utilities to play with geometry
 * 
 * @author Kevin Glass
 * @author Jonathan Chung (Converted to Phys2D shapes)
 * @author Matthew Sullivan (Added Hole Support)
 * @author Justin Espedal (Converted to Haxe and ...)
 */
class Combiner
{
	/** The tolerance for determining changes and steps */
	public static final EPSILON = 0.0001;
	
	/** The tolerance for determining direction change */
	public static final EDGE_SCALE = 1.0;
	
	/** The maximum number of points returned by an operation - prevents full lockups */
	public static final MAX_POINTS = 10000;
	
	//---
	
	public static function canCombine(target:IPoly, other:IPoly):Bool
	{
		if (!target.intersects(other)) {
			return false;
		}
		
		/* I wish I didn't have to do this, but it's important to limit combining if the
		 * shapes have opposite orientation, because that's how holes work.
		 */
		var sameOrientation:Bool = signedArea(target)*signedArea(other) >= 0; 
		
		
		// handle the case where intersects is true but really we're talking
		// about edge points
		var touches:Bool = false;

		var buttCount = 0;
		if(sameOrientation){
			for (i in 0...target.getPointCount()) {
				if(buttCount >= 2) break;

				var contained:Array<Bool> = other.contains(target.getPointX(i), target.getPointY(i));
				if (contained[0]) {
					touches = true;
					break;
				}
				// If the point is shared, we only count it the second time through.
				if (contained[1] && !other.includes(target.getPointX(i), target.getPointY(i))) {
					buttCount++;
				}
			}
			for (i in 0...other.getPointCount()) {
				if(buttCount >= 2) break;

				var contained:Array<Bool> = target.contains(other.getPointX(i), other.getPointY(i));
				if (contained[0]) {
					touches = true;
					break;
				}
				if (contained[1]) {
					buttCount++;
				} 
			}
		}
		else {
			// They must share a length of edge together to combine.
			
			var last:Bool = false;
			var x1 = 0.0;
			var x2 = 0.0;
			var y1 = 0.0;
			var y2 = 0.0;
			for (i in 0...target.getPointCount() + 1) {
				var x = target.getPointX(rationalPoint(target,i));
				var y = target.getPointY(rationalPoint(target,i));
				
				var contained:Array<Bool> = other.contains(x,y);
				if (contained[1] && !contained[0]) { // Only on the edge
					if(last){
						x2 = x;
						y2 = y;
						var flag = false;
						
						var line = ILine.fromPoints(x1, y1, x2, y2);
						for(j in 0...other.getPointCount())
						{
							var next = rationalPoint(other, j);
							if((line.contains(other.getPointX(j),other.getPointY(j))
							 || line.includes(other.getPointX(j),other.getPointY(j)))
							&& (line.contains(other.getPointX(next),other.getPointY(next))
							 || line.includes(other.getPointX(next),other.getPointY(next))))
							{
								flag = true;
								break;
							}
						}
						
						if(flag){
							touches = true;
							break;
						}
					}
					last = true;
					x1 = x;
					y1 = y;
				}
				else{
					last = false;
				}
			}
			for (i in 0...other.getPointCount() + 1) {
				var x = other.getPointX(rationalPoint(other,i));
				var y = other.getPointY(rationalPoint(other,i));
				
				var contained:Array<Bool> = target.contains(x,y);
				if (contained[1] && !contained[0]) { // Only on the edge
					if(last){
						x2 = x;
						y2 = y;
						var flag = false;
						
						var line = ILine.fromPoints(x1, y1, x2, y2);
						for(j in 0...target.getPointCount())
						{
							var next = rationalPoint(other, j);
							if((line.contains(target.getPointX(j),target.getPointY(j))
							 || line.includes(target.getPointX(j),target.getPointY(j)))
							&& (line.contains(target.getPointX(next),target.getPointY(next))
							 || line.includes(target.getPointX(next),target.getPointY(next))))
							{
								flag = true;
								break;
							}
						}
						
						if(flag){
							touches = true;
							break;
						}
					}
					last = true;
					x1 = x;
					y1 = y;
				}
				else{
					last = false;
				}
			}
		}

		if ((!touches) && (buttCount < 2)) {
			return false;
		}
		
		// so they are definitely touching, consider the union
		return true;
	}
	
	/**
	 * Perform the combination
	 * 
	 * @param target The target shape we're updating
	 * @param other The other shape in the operation
	 * @param subtract True if it's a subtract operation, otherwise it's union
	 * @return The set of shapes produced
	 */
	public static function combine(target:IPoly, other:IPoly):Array<BaseShape> {
		var targetPoints = [for(i in 0...target.getPointCount()) false];
		var otherPoints = [for(i in 0...other.getPointCount()) false];
		var shapes:Array<BaseShape> = [];
		var sameOrientation:Bool = signedArea(target)*signedArea(other) >= 0;
		for (i in 0...target.getPointCount()) {
			var contained:Array<Bool> = other.contains(target.getPointX(i), target.getPointY(i));
			if (!contained[1]) {
				if(!targetPoints[i]) {
					var combined = combineSingle(target, other, i);
					shapes.push(combined.shape);
					for(j in 0...target.getPointCount()) {
						targetPoints[j] = targetPoints[j] || combined.points1[j];
					}
					for(k in 0...other.getPointCount()) {
						otherPoints[k] = otherPoints[k] || combined.points2[k];
					}
				}
			}
		}
		for (i in 0...other.getPointCount()) {
			var contained:Array<Bool> = target.contains(other.getPointX(i), other.getPointY(i));
			if (!contained[1]) {
				if(!otherPoints[i]) {
					var combined = combineSingle(other, target, i);
					shapes.push(combined.shape);
					for(j in 0...target.getPointCount()) {
						targetPoints[j] = targetPoints[j] || combined.points2[j];
					}
					for(k in 0...other.getPointCount()) {
						otherPoints[k] = otherPoints[k] || combined.points1[k];
					}
				}
			}
		}
		if(shapes.length == 0) {
			if(sameOrientation){
				shapes.push(target); // I hope this all works as intended.
				// If the shapes being combined are identical, I want to make sure
				// that I return only one of them.  If they are the same except for the
				// orientation, then they cancel out and return nothing.
			}
		}
		return shapes;
	}
	
	/**
	 * Combine two shapes
	 * 
	 * @param target The target shape
	 * @param missing The second shape to apply
	 * @param subtract True if we should subtract missing from target, otherwise union
	 * @param start The point to start at
	 * @return The newly created shape, plus the list of processed points
	 */
	private static function combineSingle(target:IPoly, missing:IPoly, start:Int):CombinedShape {
		var current:IPoly = target;
		var other:IPoly = missing;
		var point = start;
		var dir = 1;
		
		var poly = new IPoly();
		var first = true;
		var targetPoints = [for(i in 0...target.getPointCount()) false];
		var missingPoints = [for(i in 0...missing.getPointCount()) false];
		
		var loop = 0;
		
		// while we've not reached the same point
		//var px = current.getPoint(point)[0];
		//var py = current.getPoint(point)[1];
		var px0 = current.getPointX(point);
		var py0 = current.getPointY(point);
		var px = px0;
		var py = py0;
		
		while ((px != px0) || (py != py0) || first) {
			first = false;
			loop++;
			if (loop > MAX_POINTS) {
				//trace("MAX_POINTS reached.");
				break;
			}
			// Mark the current point as processed
			if(current.includes(px, py)) {
				if(current==target){
					targetPoints[point] = true;
				}	else{
					missingPoints[point] = true;
				}
			}
			
			// add the current point to the result shape
			poly.addPoint(px,py);
			
			// if the line between the current point and the next one intersect the
			// other shape work out where on the other shape and start traversing it's 
			// path instead
			var line = getLineFromPoint(current, px, py, rationalPoint(current, point+dir));
			var hit:HitResult = intersect(other, line);
			
			if (hit != null) {
				var pt = hit.pt;
				px = pt.x;
				py = pt.y;
				point = hit.p1;
				
				if (other.includes(px, py)) {
					point = other.indexOf(px,py);
				}
				
				// swap the shapes over, we'll traverse the other one
				var temp:IPoly = current;
				current = other;
				other = temp;
			} else {
				// otherwise just move to the next point in the current shape
				point = rationalPoint(current, point+dir);
				px = current.getPointX(point);
				py = current.getPointY(point);
			}
			if((px != px0 || py != py0) && current.includes(px, py)){
				if(current==target){
					if(targetPoints[point])
					{
						//trace("Visited a point a second time, giving up.");
						break; // We don't want to loop over the same points repeatedly.  
						// Hopefully this never happens.
					}
				} else {
					if(missingPoints[point])
					{
						//trace("Visited a point a second time, giving up.");
						break; // We don't want to loop over the same points repeatedly.  
						// Hopefully this never happens.
					}
				}
			}
		}
		
		var result = new CombinedShape();
		result.shape = poly.prune(false);
		result.points1 = targetPoints;
		result.points2 = missingPoints;
		return result;
	}
	
	public static function signedArea(poly:IPoly):Float {
		var area = 0.0;
		var points = poly.getPointCount();
		var x1 = 0.0;
		var y1 = 0.0;
		var x2 = 0.0;
		var y2 = 0.0;
		for(i in 0...points-1) {
			x1 = poly.getPointX(i);
			y1 = poly.getPointY(i);
			x2 = poly.getPointX(i+1);
			y2 = poly.getPointY(i+1);
			area += (x2-x1)*(y2+y1);
		}
		x1 = poly.getPointX(points-1);
		y1 = poly.getPointY(points-1);
		x2 = poly.getPointX(0);
		y2 = poly.getPointY(0);
		area += (x2-x1)*(y2+y1);
		
		area /= 2.0;
		
		return area;
	}

	/**
	 * Intersect a line with a shape
	 * 
	 * @param shape The shape to compare
	 * @param line The line to intersect against the shape
	 * @return The result describing the intersection or null if none
	 */
	public static function intersect(shape:IPoly, line:ILine):HitResult {
		var distance = B2Math.MAX_VALUE;
		var hit:HitResult = null;
		
		for (i in 0...shape.getPointCount()) {
			var next = rationalPoint(shape, i+1);
			var local = getLine(shape, i, next);
		
			var pt = line.intersect(local, true);
			if (pt != null) {
				var newDis:Float = Vec2.distance(pt, line.getStart());
				if ((newDis < distance && newDis > EPSILON)) {
					hit = new HitResult();
					hit.pt = pt;
					hit.p1 = i;
					distance = newDis;
				}
			}
		}
		
		return hit;
	}
	
	/**
	 * Rationalise a point in terms of a given shape
	 * 
	 * @param shape The shape 
	 * @param p The index of the point
	 * @return The index that is rational for the shape
	 */
	public static function rationalPoint(shape:BaseShape, p:Int):Int {
		while (p < 0) {
			p += shape.getPointCount();
		}
		while (p >= shape.getPointCount()) {
			p -=  shape.getPointCount();
		}
		
		return p;
	}
	
	/**
	 * Get a line between two points in a shape
	 * 
	 * @param shape The shape
	 * @param s The index of the start point
	 * @param e The index of the end point
	 * @return The line between the two points
	 */
	public static function getLine(shape:BaseShape, s:Int, e:Int):ILine {
		var start = shape.getPoint(s);
		var end = shape.getPoint(e);
		
		var line = ILine.fromPoints(start[0],start[1],end[0],end[1]);
		return line;
	}

	/**
	 * Get a line between two points in a shape
	 * 
	 * @param shape The shape
	 * @param sx The x coordinate of the start point
	 * @param sy The y coordinate of the start point
	 * @param e The index of the end point
	 * @return The line between the two points
	 */
	public static function getLineFromPoint(shape:BaseShape, sx:Float, sy:Float, e:Int):ILine {
		var end = shape.getPoint(e);
		
		var line = ILine.fromPoints(sx,sy,end[0],end[1]);
		return line;
	}
}

/**
 * A lightweight description of a intersection between a shape and 
 * line.
 */
class HitResult
{
	/** The index of the first point on the target shape that forms the line */
	public var p1:Int;
	/** The position of the intersection */
	public var pt:Vec2;

	public function new()
	{
		
	}
}

/**
 * A combined shape plus a list of the points traversed in the combining.
 */
class CombinedShape
{
	public var shape:BaseShape;
	public var points1:Array<Bool>;
	public var points2:Array<Bool>;

	public function new()
	{
		
	}
}

/**
 * A simple shape describing the area covered by a body
 * 
 * @author Kevin Glass
 */
interface BaseShape
{
	function getPointCount():Int;
	function getPoint(index:Int):Array<Float>;
	function getPoints():Array<Float>;
	function intersects(shape:BaseShape):Bool;
    function closed():Bool;
    function indexOf(x:Float, y:Float):Int;
    function prune(round:Bool):BaseShape;
}

/**
 * Super class of generic shapes in the engine
 * 
 * @author Kevin Glass
 */
abstract class AbstractShape implements BaseShape
{
	/** The circular bounds that fit the shape based on the position of the body */
	private var bounds:AABox;
	
	/**
	 * Create a shape
	 * 
	 * @param bounds The bounds of the shape, or omit for a subclass
	 *               which will specify its own bounds.
	 */
	public function new(?bounds:AABox) {
		this.bounds = bounds;
	}
}

/**
 * An axis oriented used for shape bounds
 * 
 * @author Kevin Glass
 */
class AABox
{
	/** The width of the box */
	private var width:Float;
	/** The height of the box */
	private var height:Float;
	/** The x offset to the body's position of the bounds */
	private var offsetx:Float;
	/** The y offset to the body's position of the bounds */
	private var offsety:Float;
	
	/**
	 * Create a new AABox
	 * 
	 * @param offsetx The x offset to the body's position
	 * @param offsety The y offset to the body's position
	 * @param width The width of the box
	 * @param height The hieght of the box
	 */
	public function new(offsetx:Float, offsety:Float, width:Float, height:Float) {
		this.width = width;
		this.height = height;
		this.offsetx = offsetx;
		this.offsety = offsety;
	}
	
	/**
	 * Get the width of the box
	 * 
	 * @return The width of the box
	 */
	public function getWidth():Float {
		return width;
	}
	
	/**
	 * Get the height of the box
	 * 
	 * @return The height of the box
	 */
	public function getHeight():Float {
		return height;
	}
	
	/**
	 * Get the x offset to the body's position of this bounds
	 * 
	 * @return The x offset to the body's position of this bounds
	 */ 
	public function getOffsetX():Float {
		return offsetx;
	}
	
	/**
	 * Get the y offset to the body's position of this bounds
	 * 
	 * @return The y offset to this body's position of this bounds
	 */
	public function getOffsetY():Float {
		return offsety;
	}
	
	/**
	 * Check if this box touches another
	 * 
	 * @param x The x position of this box
	 * @param y The y position of this box
	 * @param other The other box to check against  
	 * @param otherx The other box's x position
	 * @param othery The other box's y position
	 * @return True if the boxes touches
	 */
	public function touches(x:Float, y:Float, other:AABox, otherx:Float, othery:Float):Bool {
		var totalWidth:Float = (other.width + width) / 2;
		var totalHeight:Float = (other.height + height) / 2;
		
		var dx:Float = Math.abs((x + offsetx) - (otherx + other.offsetx));
		var dy:Float = Math.abs((y + offsety) - (othery + other.offsety));
		
		return (totalWidth > dx) && (totalHeight > dy);
	}
	
	public function toString():String {
		return "[AABox "+width+"x"+height+"]";
	}
}

/**
 * Implemenation of a bunch of maths functions to do with lines. Note
 * that lines can't be used as dynamic shapes right now - also collision 
 * with the end of a line is undefined.
 * 
 * @author Kevin Glass
 */
class ILine extends AbstractShape
{
	/** The start point of the line */
	private var start:Vec2;
	/** The end point of the line */
	private var end:Vec2;
	/** The vector between the two points */
	private var vec:Vec2;
	/** The length of the line squared */
	private var lenSquared:Float;
	
	/** Temporary storage - declared globally to reduce GC */
	private var loc = new Vec2(0,0);
	/** Temporary storage - declared globally to reduce GC */
	private var v = new Vec2(0,0);
	/** Temporary storage - declared globally to reduce GC */
	private var v2 = new Vec2(0,0);
	/** Temporary storage - declared globally to reduce GC */
	private var proj = new Vec2(0,0);

	/** Temporary storage - declared globally to reduce GC */
	private var closest = new Vec2(0,0);
	/** Temporary storage - declared globally to reduce GC */
	private var other = new Vec2(0,0);

	/** True if this line blocks on the outer edge */
	private var outerEdge = true;
	/** True if this line blocks on the inner edge */
	private var innerEdge = true;
	
	/**
	 * Create a new line based on the origin and a single point
	 * 
	 * @param x The end point of the line
	 * @param y The end point of the line
	 * @param inner True if this line blocks on it's inner edge
	 * @param outer True if this line blocks on it's outer edge
	 */
	public static function blockingFromEndpoint(x:Float, y:Float, inner:Bool, outer:Bool) {
		var line = fromPoints(0,0,x,y);
		
		line.setBlocksInnerEdge(inner);
		line.setBlocksOuterEdge(outer);

		return line;
	}

	/**
	 * Create a new line based on the origin and a single point
	 * 
	 * @param x The end point of the line
	 * @param y The end point of the line
	 */
	public static function fromEndpoint(x:Float, y:Float) {
		return blockingFromEndpoint(x,y,true,true);
	}
	
	/**
	 * Create a new line based on two points
	 * 
	 * @param x1 The x coordinate of the start point
	 * @param y1 The y coordinate of the start point
	 * @param x2 The x coordinate of the end point
	 * @param y2 The y coordinate of the end point
	 */
	public static function fromPoints(x1:Float, y1:Float, x2:Float, y2:Float) {
		return new ILine(new Vec2(x1,y1), new Vec2(x2,y2));
	}
	
	/**
	 * Create a new line based on two points
	 * 
	 * @param start The start point
	 * @param end The end point
	 */
	public function new(start:Vec2, end:Vec2) {
		super();
		
		var radius = Math.max(start.length(), end.length());
		bounds = new AABox(0,0,radius*2,radius*2);
		
		set(start,end);
	}
	
	/**
	 * Check if this line blocks the inner side (for want of a better term)
	 * 
	 * @return True if this line blocks the inner side
	 */
	public function blocksInnerEdge():Bool {
		return innerEdge;
	}
	
	/**
	 * Indicate if this line blocks on it's inner edge
	 * 
	 * @param innerEdge True if this line blocks on it's inner edge
	 */
	public function setBlocksInnerEdge(innerEdge:Bool):Void {
		this.innerEdge = innerEdge;
	}

	/**
	 * Check if this line blocks the outer side (for want of a better term)
	 * 
	 * @return True if this line blocks the outer side
	 */
	public function blocksOuterEdge():Bool {
		return outerEdge;
	}

	/**
	 * Indicate if this line blocks on it's outer edge
	 * 
	 * @param outerEdge True if this line blocks on it's outer edge
	 */
	public function setBlocksOuterEdge(outerEdge:Bool):Void {
		this.outerEdge = outerEdge;
	}
	
	/**
	 * Get the start point of the line
	 * 
	 * @return The start point of the line
	 */
	public function getStart():Vec2 {
		return start;
	}

	/**
	 * Get the end point of the line
	 * 
	 * @return The end point of the line
	 */
	public function getEnd():Vec2 {
		return end;
	}
	
	/**
	 * Find the length of the line
	 * 
	 * @return The the length of the line
	 */
	public function length():Float {
		return vec.length();
	}
	
	/**
	 * Find the length of the line squared (cheaper and good for comparisons)
	 * 
	 * @return The length of the line squared
	 */
	public function lengthSquared():Float {
		return vec.lengthSquared();
	}
	
	/**
	 * Configure the line
	 * 
	 * @param start2 The start point of the line
	 * @param end2 The end point of the line
	 */
	public function set(start2:Vec2, end2:Vec2):Void {
		this.start = start2;
		this.end = end2;
		
		vec = end2.clone();
		vec.sub(start2);
		
		lenSquared = vec.length();
		lenSquared *= lenSquared;
	}
	
	/**
	 * Get the x direction of this line
	 * 
	 * @return The x direction of this line
	 */
	public function getDX():Float {
		return end.x - start.x;
	}

	/**
	 * Get the y direction of this line
	 * 
	 * @return The y direction of this line
	 */
	public function getDY():Float {
		return end.y - start.y;
	}
	
	/**
	 * Get the x coordinate of the start point
	 * 
	 * @return The x coordinate of the start point
	 */
	public function getX1():Float {
		return start.x;
	}

	/**
	 * Get the y coordinate of the start point
	 * 
	 * @return The y coordinate of the start point
	 */
	public function getY1():Float {
		return start.y;
	}

	/**
	 * Get the x coordinate of the end point
	 * 
	 * @return The x coordinate of the end point
	 */
	public function getX2():Float {
		return end.x;
	}

	/**
	 * Get the y coordinate of the end point
	 * 
	 * @return The y coordinate of the end point
	 */
	public function getY2():Float {
		return end.y;
	}
	
	/**
	 * Get the shortest distance from a point to this line
	 * 
	 * @param point The point from which we want the distance
	 * @return The distance from the line to the point
	 */
	public function distance(point:Vec2):Float {
		return Math.sqrt(distanceSquared(point));
	}
	
	/** 
	 * Get the shortest distance squared from a point to this line
	 * 
	 * @param point The point from which we want the distance
	 * @return The distance squared from the line to the point
	 */
	public function distanceSquared(point:Vec2):Float {
		getClosestPoint(point, closest);
		closest.sub(point);
		
		var result = closest.lengthSquared();
		
		return result;
	}
	
	/**
	 * Get the closest point on the line to a given point
	 * 
	 * @param point The point which we want to project
	 * @param result The point on the line closest to the given point
	 */
	public function getClosestPoint(point:Vec2, result:Vec2):Void {
		loc.set(point);
		loc.sub(start);
		
		v.set(vec);
		v2.set(vec);
		v2.negateLocal();
		
		v.normalize();
		proj = Vec2.project(loc, v);
		if (proj.lengthSquared() > vec.lengthSquared()) {
			result.set(end);
			return;
		}
		proj.add(start);
		
		other.set(proj);
		other.sub(end);
		if (other.lengthSquared() > vec.lengthSquared()) {
			result.set(start);
			return;
		}
		
		result.set(proj);
		return;
	}

	/**
	 * @see org.phys2d.BaseShape#getSurfaceFactor()
	 */
	public function getSurfaceFactor():Float {
		return lengthSquared() / 2;
	}
	
	/**
	 * Get a line starting a x,y and ending offset from the current
	 * end point. Curious huh?
	 * 
	 * @param displacement The displacement of the line
	 * @param rotation The rotation of the line in radians
	 * @return The newly created line
	 */
	public function getPositionedLine(displacement:Vec2, rotation:Float):ILine {
		var verts:Array<Vec2> = getVertices(displacement, rotation);
		var line:ILine = new ILine(verts[0], verts[1]);
		
		return line;
	}
	
	/**
	 * Return a translated and rotated line.
	 * 
	 * @param displacement The displacement of the line
	 * @param rotation The rotation of the line in radians
	 * @return The two endpoints of this line
	 */
	public function getVertices(displacement:Vec2, rotation:Float):Array<Vec2> {
		var cos = Math.cos(rotation);
		var sin = Math.sin(rotation);
		
		var endPoints = [
			new Vec2(
				getX1() * cos - getY1() * sin,
				getY1() * cos + getX1() * sin),
			new Vec2(
				getX2() * cos - getY2() * sin,
				getY2() * cos + getX2() * sin)
		];
		
		endPoints[0].add(displacement);
		endPoints[1].add(displacement);
		
		return endPoints;
	}
	
	/**
	 * Move this line a certain amount
	 * 
	 * @param v The amount to move the line
	 */
	public function move(v:Vec2):Void {
		var temp = start.clone();
		temp.add(v);
		start = temp;
		temp = end.clone();
		temp.add(v);
		end = temp;
	}
	
	public function toString():String {
		return "[Line "+start+","+end+"]";
	}
	
	/**
	 * Intersect this line with another
	 * 
	 * @param other The other line we should intersect with
	 * @return The intersection point or null if the lines are parallel
	 */
	public function intersect(other:ILine, limit:Bool):Vec2 {
		var dx1:Float = end.x - start.x;
		var dx2:Float = other.end.x - other.start.x;
		var dy1:Float = end.y - start.y;
		var dy2:Float = other.end.y - other.start.y;
		var denom:Float = (dy2 * dx1) - (dx2 * dy1);
		
		if (denom == 0) {
			return null;
		}
		
		var ua:Float = (dx2 * (start.y - other.start.y)) - (dy2 * (start.x - other.start.x));
		ua /= denom;
		var ub:Float = (dx1 * (start.y - other.start.y)) - (dy1 * (start.x - other.start.x));
		ub /= denom;
		
		//Needed for combining
		if (limit && ((ua < 0) || (ua > 1) || (ub < 0) || (ub > 1))) {
			return null;			
		}
		
		var u:Float = ua;
		
		var ix:Float = start.x + (u * (end.x - start.x));
		var iy:Float = start.y + (u * (end.y - start.y));
		
		return new Vec2(ix,iy);
	}
	
	public function getWidth():Float
	{
		return Math.abs(getX2() - getX1());
	}
	
	public function getHeight():Float
	{
		return Math.abs(getY2() - getY1());
	}
	
	public function getPointCount():Int
	{
		return 2;
	}
	
	public function getPoint(index:Int):Array<Float>
	{
		var points = getPoints();
		
		return [points[index*2], points[index*2+1]];
	}
	
	public function contains(x:Float, y:Float):Bool
	{
		var points = getPoints();
		
    	if (points.length == 0) {
    		return false;
    	}
    	
        var result = false;
        var xnew:Float;
        var ynew:Float;
        var xold:Float;
        var yold:Float;
        var x1:Float;
        var y1:Float;
        var x2:Float;
        var y2:Float;
        var npoints = points.length;

        xold=points[npoints - 2];
        yold=points[npoints - 1];
        var i = 0;
        while(i < npoints) {
             xnew = points[i];
             ynew = points[i + 1];
             if (xnew > xold) {
                  x1 = xold;
                  x2 = xnew;
                  y1 = yold;
                  y2 = ynew;
             }
             else {
                  x1 = xnew;
                  x2 = xold;
                  y1 = ynew;
                  y2 = yold;
             }
             if ((xnew < x) == (x <= xold)          /* edge "open" at one end */
              && (y - y1) * (x2 - x1)
               < (y2 - y1) * (x - x1)) {
                  result = !result;
             }
             xold = xnew;
             yold = ynew;
             i+=2;
        }
        
        return result;
	}
	
	public function includes(x:Float, y:Float):Bool
	{
		var points = getPoints();
		
		var i = 0;
    	while(i < points.length) {
    		if ((points[i] == x) && (points[i+1] == y)) {
    			return true;
    		}
    		i += 2;
    	}
    	
    	return false;
	}
	
	public function getPoints():Array<Float>
	{
		return [
			getX1(),
			getY1(),
			getX2(),
			getY2()
		];
	}
	
	public function intersects(shape:BaseShape):Bool
	{
		var result = false;
        var points:Array<Float> = getPoints();           // (x3, y3)  and (x4, y4)
        var thatPoints:Array<Float> = shape.getPoints(); // (x1, y1)  and (x2, y2)
        var length:Int = points.length;
        var thatLength:Int = thatPoints.length;
        var unknownA:Float;
        var unknownB:Float;
        
        if (!closed()) {
        	length -= 2;
        }
        if (!shape.closed()) {
        	thatLength -= 2;
        }
        
        var i = 0;
        while(i < length) {
        	var iNext = i+2;
	    	if (iNext >= points.length) {
	    		iNext = 0;
	    	}
	    	
	    	var j = 0;
            while(j < thatLength) {
            	var jNext = j+2;
            	if (jNext >= thatPoints.length) {
            		jNext = 0;
            	}

                unknownA = (((points[iNext] - points[i]) * (thatPoints[j + 1] - points[i + 1])) - 
                        ((points[iNext+1] - points[i + 1]) * (thatPoints[j] - points[i]))) / 
                        (((points[iNext+1] - points[i + 1]) * (thatPoints[jNext] - thatPoints[j])) - 
                                ((points[iNext] - points[i]) * (thatPoints[jNext+1] - thatPoints[j + 1])));
                unknownB = (((thatPoints[jNext] - thatPoints[j]) * (thatPoints[j + 1] - points[i + 1])) - 
                        ((thatPoints[jNext+1] - thatPoints[j + 1]) * (thatPoints[j] - points[i]))) / 
                        (((points[iNext+1] - points[i + 1]) * (thatPoints[jNext] - thatPoints[j])) - 
                                ((points[iNext] - points[i]) * (thatPoints[jNext+1] - thatPoints[j + 1])));
                
                if(unknownA >= 0 && unknownA <= 1 && unknownB >= 0 && unknownB <= 1) {
                    result = true;
                    break;
                }
                j += 2;
            }
            if(result) {
                break;
            }
            i += 2;
        }

        return result;
	}
	
    public function closed():Bool
	{
		return false;
	}
    
    public function indexOf(x:Float, y:Float):Int
	{
    	var points = getPoints();
    	
    	var i = 0;
    	while (i < points.length) {
    		if ((points[i] == x) && (points[i+1] == y)) {
    			return Std.int(i / 2);
    		}
    		i += 2;
    	}
    	
    	return -1;
	}
    
    public function prune(round:Bool):BaseShape {
    	var result = new IPoly();
    	
    	for (i in 0...getPointCount()) {
    		var next:Int = i+1 >= getPointCount() ? 0 : i+1;
    		var prev:Int = i-1 < 0 ? getPointCount() - 1 : i-1;
    		
    		var dx1:Float = getPoint(i)[0] - getPoint(prev)[0];
    		var dy1:Float = getPoint(i)[1] - getPoint(prev)[1];
    		var dx2:Float = getPoint(next)[0] - getPoint(i)[0];
    		var dy2:Float = getPoint(next)[1] - getPoint(i)[1];
    		
    		var len1:Float = Math.sqrt((dx1*dx1) + (dy1*dy1));
    		var len2:Float = Math.sqrt((dx2*dx2) + (dy2*dy2));
    		dx1 /= len1;
    		dy1 /= len1;
    		dx2 /= len2;
    		dy2 /= len2;
    		
    		if ((dx1 != dx2) || (dy1 != dy2)) {
    			result.addPoint(getPoint(i)[0],getPoint(i)[1]);
    		}
    	}
    	
    	return result;
    }
}

/**
 * A polygon represented by a list of its vertices in counterclockwise
 * ordering. Note that the term 'counterclockwise' depends on the
 * orientation of the axes: if x points to the right and y points up,
 * the vertices are counter clockwise.
 * This means that on many displays the ordering of vertices will be
 * clockwise because the y axis is pointing down.
 * 
 * TODO: the polygon is immutable but that could be changed
 * 
 * @author Gideon Smeding
 *
 */
class IPoly extends AbstractShape
{
	/** The vertices of this polygon in counterclockwise order */
	private var vertices:Array<Vec2>;
	private var cache:Array<Float>;

	private var allowDuplicatePoints:Bool;
	
	/** Construct the polygon with a list of vertices
	 * sorted in counterclockwise order.
	 * Note that all the vector values will be copied.
	 * 
	 * Throws an exception when too few vertices (&lt;3) are supplied.
	 * TODO: throw an exception when the vertices arent counterclockwise?
	 * 
	 * @param vertices Vertices sorted in counterclockwise order
	 */
	public function new(?vertices:Array<Vec2>) {
		super();

		if(vertices == null)
		{
			this.vertices = [];
			return;
		}

		if ( vertices.length < 3 )
			throw "A polygon can not have fewer than 3 edges!";
		
		this.vertices = [for(i in 0...vertices.length) vertices[i].clone()];
	}
	
    /**
     * Add a point to the polygon
     * 
     * @param x The x coordinate of the point
     * @param y The y coordinate of the point
     */
    public function addPoint(x:Float, y:Float):Void {
    	if(!allowDuplicatePoints && includes(x, y))
    		return;

    	vertices.push(new Vec2(x, y));
    	cache = null;
    }
    
    //Returns a copy
    public function scale(sx:Int, sy:Int):IPoly
    {
    	var p = new IPoly(vertices);
    	
    	for(i in 0...vertices.length)
    	{
    		p.vertices[i].x *= sx;
    		p.vertices[i].y *= sy;
    	}

		return p;
    }
    
    //Returns a copy
    public function translate(sx:Int, sy:Int):IPoly
    {
    	var p = new IPoly(vertices);
    	
    	for(i in 0...vertices.length)
    	{
    		p.vertices[i].x += sx;
    		p.vertices[i].y += sy;
    	}

		return p;
    }
	
	/**
	 * Returns a copy of the list of vertices. The vertices are sorted
	 * counterclockwise.
	 * 
	 * @return this polygons vertices
	 */
	public function getVertices():Array<Vec2> {
		return [for(i in 0...vertices.length) vertices[i]];
	}

	public function getPointCount():Int
	{
		return vertices.length;
	}
	
	public function getPointX(index:Int):Float
	{
		return vertices[index].x;
	}
	
	public function getPointY(index:Int):Float
	{
		return vertices[index].y;
	}
	
	public function getPoint(index:Int):Array<Float>
	{
		return [getPointX(index), getPointY(index)];
	}
	
	//Yikes, don't call this every frame. Only meant for the shape combiner.
	/**
	 * First element is strictly inside, second element includes the edges.
	 */
	public function contains(x:Float, y:Float):Array<Bool>
	{
		var points = getPoints();
		
    	if (points.length == 0) {
    		var result = [false, false];
    		return result;
    	}
    	
        var result1:Bool = false;
        var result2:Bool = false;
        var result3:Bool = false;
        var result4:Bool = false;
        var xnew:Float = 0.0;
        var ynew:Float = 0.0;
        var xold:Float = 0.0;
        var yold:Float = 0.0;
        var x1:Float = 0.0;
        var y1:Float = 0.0;
        var x2:Float = 0.0;
        var y2:Float = 0.0;
        var npoints = points.length;

        xold=points[npoints - 2];
        yold=points[npoints - 1];
        var i = 0;
        while(i < npoints) {
             xnew = points[i];
             ynew = points[i + 1];
             if (xnew > xold) {
                  x1 = xold;
                  x2 = xnew;
                  y1 = yold;
                  y2 = ynew;
             }
             else {
                  x1 = xnew;
                  x2 = xold;
                  y1 = ynew;
                  y2 = yold;
             }
             var temp1:Float = (y - y1) * (x2 - x1);
             var temp2:Float = (y2 - y1) * (x - x1);
             
             if ((xnew < x) == (x <= xold)
              && temp1 <= temp2) {
                  result1 = !result1;
             }
             if ((xnew <= x) == (x < xold)
                     && temp1 <= temp2) {
                         result2 = !result2;
                    }
             if ((xnew < x) == (x <= xold)
                     && temp1 < temp2) {
                         result3 = !result3;
                    }
             if ((xnew <= x) == (x < xold)
                     && temp1 < temp2) {
                         result4 = !result4;
                    }
             // I need the polygons to be closed on all edges sometimes, and I can't find
             // ANY way other than doing 4 whole tests...
             // Maybe winding number would be workable.
             xold = xnew;
             yold = ynew;

             i += 2;
        }
        var isInside:Bool = result1&&result2&&result3&&result4&&!includes(x,y); // strictly inside
        var withinEdges:Bool = result1||result2||result3||result4||includes(x,y); // inside or on edges
        
        return [isInside, withinEdges];
	}
	
	public function includes(x:Float, y:Float):Bool
	{
		var points = getPoints();
		
		var i = 0;
		while(i < points.length) {
    		if ((points[i] == x) && (points[i+1] == y)) {
    			return true;
    		}
    		i += 2;
    	}
    	
    	return false;
	}
	
	public function getPoints():Array<Float>
	{
		if(cache != null)
		{
			return cache;
		}
		
		var points = [for(i in 0...vertices.length*2) 0.0];
		var counter = 0;
		
		for(v in vertices)
		{
			points[counter] = v.x;
			points[counter+1] = v.y;
			counter += 2;
		}
		
		return cache = points;
	}
	
	public function intersects(shape:BaseShape):Bool
	{
        var result = false;
        var points = getPoints();           // (x3, y3)  and (x4, y4)
        var thatPoints = shape.getPoints(); // (x1, y1)  and (x2, y2)
        var length = points.length;
        var thatLength = thatPoints.length;
        var unknownA:Float = 0.0;
        var unknownB:Float = 0.0;
        
        if (!closed()) {
        	length -= 2;
        }
        if (!shape.closed()) {
        	thatLength -= 2;
        }
        
        var i = 0;
        while(i < length) {        	
        	var iNext = i+2;
	    	if (iNext >= points.length) {
	    		iNext = 0;
	    	}
	    	
	    	var j = 0;
            while(j < thatLength) {
            	var jNext = j+2;
            	if (jNext >= thatPoints.length) {
            		jNext = 0;
            	}

                unknownA = (((points[iNext] - points[i]) * (thatPoints[j + 1] - points[i + 1])) - 
                        ((points[iNext+1] - points[i + 1]) * (thatPoints[j] - points[i]))) / 
                        (((points[iNext+1] - points[i + 1]) * (thatPoints[jNext] - thatPoints[j])) - 
                                ((points[iNext] - points[i]) * (thatPoints[jNext+1] - thatPoints[j + 1])));
                unknownB = (((thatPoints[jNext] - thatPoints[j]) * (thatPoints[j + 1] - points[i + 1])) - 
                        ((thatPoints[jNext+1] - thatPoints[j + 1]) * (thatPoints[j] - points[i]))) / 
                        (((points[iNext+1] - points[i + 1]) * (thatPoints[jNext] - thatPoints[j])) - 
                                ((points[iNext] - points[i]) * (thatPoints[jNext+1] - thatPoints[j + 1])));
                
                if(unknownA >= 0 && unknownA <= 1 && unknownB >= 0 && unknownB <= 1) {
                    result = true;
                    break;
                }
                j += 2;
            }
            if(result) {
                break;
            }
            i += 2;
        }

        return result;
	}
	
    public function closed():Bool
	{
		return true;
	}
	
    public function indexOf(x:Float, y:Float):Int
	{
    	var points = getPoints();
    	
    	var i = 0;
    	while(i < points.length) {
    		if ((points[i] == x) && (points[i+1] == y)) {
    			return Std.int(i / 2);
    		}
    		i += 2;
    	}
    	
    	return -1;
	}
    
    public function prune(round:Bool):BaseShape {
    	var result = new IPoly();
    	result.allowDuplicatePoints = allowDuplicatePoints;
    	
    	for (i in 0...getPointCount()) {
    		var next:Int = i+1 >= getPointCount() ? 0 : i+1;
    		var prev:Int = i-1 < 0 ? getPointCount() - 1 : i-1;

    		var dx1:Float = getPointX(i) - getPointX(prev);
    		var dy1:Float = getPointY(i) - getPointY(prev);
    		var dx2:Float = getPointX(next) - getPointX(i);
    		var dy2:Float = getPointY(next) - getPointY(i);
    		
    		var len1:Float = Math.sqrt((dx1*dx1) + (dy1*dy1));
    		var len2:Float = Math.sqrt((dx2*dx2) + (dy2*dy2));
    		if((len1 == 0) || (len2 == 0))
    			continue;
    		dx1 /= len1;
    		dy1 /= len1;
    		dx2 /= len2;
    		dy2 /= len2;
    		
    		if ((dx1 != dx2) || (dy1 != dy2)) {
    			if(round)
    				result.addPoint(Math.round(getPointX(i)),Math.round(getPointY(i)));
    			else
    				result.addPoint(getPointX(i),getPointY(i));
    		}
    	}
    	
    	return result;
    }
    
    public function setAllowDuplicatePoints(allowDuplicatePoints:Bool):Void
    {
        this.allowDuplicatePoints = allowDuplicatePoints;
    }
    
    public function toString():String //easier debugging
    {
    	var s = "[Poly ";
    	for(v in vertices)
    	{
    		s += v.toString() + ", ";
    	}
    	s = s.substring(0, s.length - 2);
    	s += "]";
    	return s;
    }
}

class Vec2
{
	/** A "close to zero" float epsilon value for use */
    public static final EPSILON = 1.1920928955078125E-7;

	public var hash:Int = 0;
    public var x:Float;
    public var y:Float;

    public function new(?x:Float, ?y:Float)
    {
        this.x = if(x == null) 0.0 else x;
        this.y = if(y == null) 0.0 else y;
    }

    /** Zero out this vector. */
    public function setZero():Void
    {
        x = 0.0;
        y = 0.0;
        hash = 0;
    }

    /** Set the vector component-wise. */
    public function setXY(x:Float, y:Float):Void 
    {
        this.x = x;
        this.y = y;
        hash = 0;
    }

    /** Set this vector to another vector. */
    public function set(v:Vec2):Void 
    {
        this.x = v.x;
        this.y = v.y;
        hash = 0;
    }

    /** Return the sum of this vector and another; does not alter either one. */
    public function add(v:Vec2):Vec2
    {
        return new Vec2(x + v.x, y + v.y);
    }

    /** Return the difference of this vector and another; does not alter either one. */
    public function sub(v:Vec2):Vec2
    {
        return new Vec2(x - v.x, y - v.y);
    }

    /** Return this vector multiplied by a scalar; does not alter this vector. */
    public function mul(a:Float):Vec2
    {
        return new Vec2(x * a, y * a);
    }
    
    /** Return this vector divided by a scalar; does not alter this vector. */
    public function div(a:Float):Vec2
    {
        return new Vec2(x / a, y / a);
    }

    /** Return the negation of this vector; does not alter this vector. */
    public function negate():Vec2
    {
        return new Vec2(-x, -y);
    }

    /** Flip the vector and return it - alters this vector. */
    public function negateLocal():Vec2
    {
        x = -x;
        y = -y;
        hash = 0;
        return this;
    }

    /** Add another vector to this one and return result - alters this vector. */
    public function addLocal(v:Vec2):Vec2
    {
        x += v.x;
        y += v.y;
        hash = 0;
        return this;
    }

    /** Subtract another vector from this one and return result - alters this vector. */
    public function subLocal(v:Vec2):Vec2
    {
        x -= v.x;
        y -= v.y;
        hash = 0;
        return this;
    }

    /** Multiply this vector by a number and return result - alters this vector. */
    public function mulLocal(a:Float):Vec2
    {
        x *= a;
        y *= a;
        hash = 0;
        return this;
    }
    
    /** Divide this vector by a number and return result - alters this vector. */
    public function divLocal(a:Float):Vec2
    {
        x /= a;
        y /= a;
        hash = 0;
        return this;
    }

    /** Return the length of this vector. */
    public function length():Float
    {
        return Math.sqrt(x * x + y * y);
    }
    
    /** Return the squared length of this vector. */
    public function lengthSquared():Float
    {
    	return (x*x + y*y);
    }

    /** Normalize this vector and return the length before normalization.  Alters this vector. */
    public function normalize():Float
    {
        var length = length();
        if (length < EPSILON) {
            return 0.0;
        }

        var invLength = 1.0 / length;
        x *= invLength;
        y *= invLength;
        hash = 0;
        return length;
    }
    
    /** Truncate this vector to the specified length. Alters this vector. */
    public function truncate(maxLength:Float):Vec2
    {
    	if(length() < maxLength)
    	{
    		return this;
    	}
    	
        normalize();
        return mulLocal(maxLength);
    }

    /** True if the vector represents a pair of valid, non-infinite floating point numbers. */ 
    public function isValid():Bool
    {
        return
        	!Math.isNaN(x) && Math.isFinite(x) &&
        	!Math.isNaN(y) && Math.isFinite(y);
    }

    /** Return a new vector that has positive components. */
    public function abs():Vec2
    {
        return new Vec2(Math.abs(x), Math.abs(y));
    }

    /** Return a copy of this vector. */
    public function clone():Vec2
    {
        return new Vec2(x, y);
    }
    
    /** Return a normalized copy of this vector. */
    public function normalizedClone():Vec2
    {
    	var v = clone();
    	v.normalize();
    	return v;
    }
    
    /** Return a truncated copy of this vector. */
    public function truncatedClone(maxLength:Float):Vec2
    {
    	var v = clone();
    	return v.truncate(maxLength);
    }

    public function toString():String
    {
        return "(" + x + "," + y + ")";
    }

    /*
     * Static
     */
    
    public static function absV(a:Vec2):Vec2 
    {
    	return new Vec2(Math.abs(a.x), Math.abs(a.y));
    }
    
    public static function dot(a:Vec2, b:Vec2):Float
    {
        return a.x * b.x + a.y * b.y;
    }
    
    public static function project(a:Vec2, target:Vec2):Vec2
    {
    	var dp = dot(a, target);
    	var mag2 = target.lengthSquared();
    	var result = target.mul(dp / mag2);
    	return result;
    }

    public static function distance(a:Vec2, b:Vec2):Float
    {
    	return Math.sqrt(distanceSquared(a, b));
    }
    
    public static function distanceSquared(a:Vec2, b:Vec2):Float
    {
    	var dx:Float = b.x - a.x;
		var dy:Float = b.y - a.y;
		
		return (dx * dx) + (dy * dy);
	}

	public static function cross(a:Vec2, b:Vec2):Float
    {
        return a.x * b.y - a.y * b.x;
    }

    public static function crossVF(a:Vec2, s:Float):Vec2
    {
        return new Vec2(s * a.y, -s * a.x);
    }

    public static function crossFV(s:Float, a:Vec2):Vec2
    {
        return new Vec2(-s * a.y, s * a.x);
    }

    public static function min(a:Vec2, b:Vec2):Vec2
    {
        return new Vec2(a.x < b.x ? a.x : b.x, a.y < b.y ? a.y : b.y);
    }

    public static function max(a:Vec2, b:Vec2):Vec2
    {
        return new Vec2(a.x > b.x ? a.x : b.x, a.y > b.y ? a.y : b.y);
    }
    
	public function hashCode():Int
	{
		if(hash == 0)
		{
			var x64 = Int64.fromFloat(x);
			var y64 = Int64.fromFloat(y);

			hash = 17;
			hash = hash * 37 + x64.high;
			hash = hash * 37 + x64.low;
			hash = hash * 37 + y64.high;
			hash = hash * 37 + y64.low;
		}

		return hash;
	}

	public function equals(other:Vec2):Bool
	{
		return x == other.x && y == other.y;
	}

	public function winding(b:Vec2, c:Vec2):Float
	{
		return cross(b.sub(this), c.sub(b)); // < 0 = right > 0 = left
	}
}