package;

import haxe.Json;
import sys.io.File;

class Main {

	public static var libName:String = null;
	public static var outputText = "";
	public static var headerName:String = "";
	public static var functionPrefixToRemove:String = "";

	static var classList:Array<String> = [];
	static var invalidKeywords = ["function", "override"];

	public static function main() {

		var inputPath:String = null;
		var outputPath:String = null;

		final args = Sys.args();
		
		var argIndex = 0;
		while(argIndex < args.length) {
			switch(args[argIndex]) {
				case "-i":
					argIndex++;
					inputPath = args[argIndex];
				case "-o":
					argIndex++;
					outputPath = args[argIndex];
				case "-lib":
					argIndex++;
					libName = args[argIndex];
				case "-removeFunctionPrefix":
					argIndex++;
					functionPrefixToRemove = args[argIndex];
			}
			argIndex++;
		}

		if (inputPath == null) {
			trace("Input path not specified, use -i [path]");
			return;
		}
		if (outputPath == null) {
			trace("Output path not specified, use -o [path]");
			return;
		}
		if (libName == null) {
			trace("Lib name not specified, use -lib [name]");
			return;
		}
				
		var input:Dynamic = cast Json.parse(File.getContent(inputPath));

		outputText = 'package backend.${libName.toLowerCase()};\n';
		headerName = 'linc_${libName.toLowerCase()}.h';

		var typedefs:Array<Dynamic> = input.namespace.typedefs;
		var functions:Array<Dynamic> = input.namespace.functions;
		var enums:Array<Dynamic> = input.namespace.enums;
		var classes:Array<Dynamic> = input.namespace.classes;

		for (def in classes) { //prep names first, we need to swap to use classNative if it has one
			var name:String = def.class_decl.typename.segments[0].name;
			classList.push(name);
		}
		for (def in enums) {
			var name:String = def.typename.segments[0].name;
			classList.push(name);
		}

		convertClasses(classes);
		convertEnums(enums);
		convertTypedefs(typedefs);
		convertFunctions(functions);

		File.saveContent(outputPath, outputText);
	}

	public static function convertTypedefs(typedefs:Array<Dynamic>) {

		for (def in typedefs) {
			
			var name:String = def.name;
			var type:Dynamic = def.type;

			if (type.ptr_to != null) { //function
				if (type.ptr_to.typename != null) {
					var typename:Dynamic = type.ptr_to.typename;
					if (typename.classkey == null) {
						var t:String = typename.segments[0].name;
						outputText += '\ntypedef $name = cpp.RawPointer<${getHxType(t)}>;';
					} else if (typename.classkey == "struct") {
						outputText += '\ntypedef $name = cpp.RawPointer<Void>;'; //opaque pointer i guess?
					}
				} else {
					var ret:Dynamic = type.ptr_to.return_type;
					var params:Array<Dynamic> = type.ptr_to.parameters;

					var paramsOutput:String = "";
					for (p in params) {
						paramsOutput += parseType(p.type) + " -> ";
					}

					outputText += '\ntypedef ${name}Def = ${paramsOutput}${parseType(ret)};';
					outputText += '\ntypedef $name = cpp.Callable<${name}Def>;';
				}
			}

			if (type.typename != null) {
				var typename:Dynamic = type.typename;
				if (typename.classkey == null) {
					var t:String = typename.segments[0].name;
					outputText += '\ntypedef $name = ${getHxType(t)};';
				} else if (typename.classkey == "struct" || typename.classkey == "union") {
					if (!classList.contains(name)) { //so we know if its an opaque struct
						outputText += '\n@:keep @:include("$headerName") @:native("$name")';
						outputText += '\nextern class $name {}';
					}
				}
			}
		}
	}

	public static function convertClasses(classes:Array<Dynamic>) {

		for (def in classes) {
			
			var name:String = def.class_decl.typename.segments[0].name;
			var classkey:String = def.class_decl.typename.classkey;

			var fields:Array<Dynamic> = def.fields;
			var fieldsOutput:String = "";
			for (field in fields) {
				if (field.type.ptr_to != null && field.type.ptr_to.return_type != null) { //local function

					var ret:Dynamic = field.type.ptr_to.return_type;
					var params:Array<Dynamic> = field.type.ptr_to.parameters;

					var paramsOutput:String = "";
					for (p in params) {
						paramsOutput += parseType(p.type) + " -> ";
					}

					var funcType = '${name}_${field.name}';
					outputText += '\ntypedef ${funcType}Def = ${paramsOutput}${parseType(ret)};';
					outputText += '\ntypedef $funcType = cpp.Callable<${funcType}Def>;';

					fieldsOutput += '\n\tpublic var ${field.name}:${funcType};';
					continue;
				}
				//trace(field.name, parseType(field.type));

				if (invalidKeywords.contains(field.name)) {
					fieldsOutput += '\n\t@:native("${field.name}") public var ${field.name}_:${parseType(field.type)};';
					continue;
				}


				if (field.type.typename != null && field.type.typename.classkey == "union") {
					fieldsOutput += '\n\t//public var ${field.name};'; //TODO
					continue;
				}

				fieldsOutput += '\n\tpublic var ${field.name}:${parseType(field.type)};';
			}

			if (classkey == "struct" || classkey == "union") {

				outputText += '\n@:keep @:structAccess @:include("$headerName") @:native("${name}")';
				outputText += '\nextern class ${name}Native {';
				outputText += fieldsOutput;
				outputText += '\n}';

				outputText += '\n@:keep @:include("$headerName") @:native("cpp.Reference<${name}>")';
				outputText += '\nextern class ${name}Ref extends ${name}Native {}';
				outputText += '\n@:keep @:include("$headerName") @:native("cpp.Struct<${name}>")';
				outputText += '\nextern class ${name}Struct extends ${name}Ref {}';

				outputText += '\n@:forward() @:transitive';
				outputText += '\nabstract ${name}(${name}Struct) from ${name}Struct to ${name}Struct {';

				outputText += '\n\toverload extern public inline function new() { this = untyped __cpp__("${name}()"); }';
				outputText += '\n\toverload extern public inline function new(v:${name}Struct) { this = v; }';
				outputText += '\n\toverload extern public inline function new(v:${name}Native) { this = cast v; }';
				outputText += '\n';
				outputText += '\n\t@:from @:noCompletion public static inline function fromNative(v:${name}Native):${name} { return new ${name}(v); }';
				outputText += '\n\t@:to @:noCompletion public static inline function toNative(v:${name}):${name}Native { return cast v; }';
				outputText += '\n\t@:from @:noCompletion public static inline function fromStruct(v:${name}Struct):${name} { return new ${name}(v); }';
				outputText += '\n\t@:to @:noCompletion public static inline function toStruct(v:${name}):${name}Struct { return cast v; }';
				outputText += '\n\t@:to @:noCompletion public static extern inline function autoToPointer(v:${name}):cpp.RawPointer<${name}Native> { return untyped __cpp__("&{0}.get()", v); }';
				outputText += '\n';
				outputText += '\n\tpublic static inline function allocNativeArray(size:Int):cpp.Pointer<${name}Native> {';
				outputText += '\n\t\treturn size > 0 ? cast cpp.NativeGc.allocGcBytes(cpp.Stdlib.sizeof(${name}Native) * size) : null;';
				outputText += '\n\t}';
				outputText += '\n}\n';
			}
		}
	}

	static var numbers:Array<String> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"];

	public static function convertEnums(enums:Array<Dynamic>) {

		for (def in enums) {
			var name:String = def.typename.segments[0].name;
			var classkey:String = def.typename.classkey;

			var values:Array<Dynamic> = def.values;
			var valuesOutput:String = "";

			var prefix:String = def.values[0].name; //guess prefix
			prefix = prefix.substring(0, prefix.lastIndexOf("_")+1);
			//trace(name, prefix);

			for (value in values) {
				var n:String = value.name;
				n = n.substring(prefix.length);
				if (numbers.contains(n.charAt(0))) n = "_" + n; //cant start with number
				valuesOutput += '\n\t@:native("${value.name}") public static var ${n}:Int;';
			}

			outputText += '\n@:keep @:include("$headerName") @:native("$name")';
			outputText += '\nextern class ${name}Native {}';
			outputText += '\n@:keep @:include("$headerName")';
			outputText += '\nextern enum abstract $name(Int) from Int to Int {';
			outputText += valuesOutput;
			outputText += '\n}';
		}

	}

	public static function convertFunctions(functions:Array<Dynamic>) {

		outputText += '\n\n@:keep';
		outputText += '\n@:include("$headerName")';
		outputText += '\n#if !display';
		outputText += '\n@:build(backend.Linc.touch())';
		outputText += '\n@:build(backend.Linc.xml("${libName.toLowerCase()}"))';
		outputText += '\n#end';
		outputText += '\nextern class ${libName} {';
		
		for (def in functions) {
			

			var ret:Dynamic = def.return_type;
			var params:Array<Dynamic> = def.parameters;
			var name:String = def.name.segments[0].name;
			var hxName:String = name;
			if (functionPrefixToRemove != "" && hxName.indexOf(functionPrefixToRemove) == 0) {
				hxName = hxName.substring(functionPrefixToRemove.length);
			}

			var earlyOut:Bool = false;

			var paramsOutput:String = "";
			for (i in 0...params.length) {
				var param:Dynamic = params[i];
				var hxName:String = param.name;
				var hxType:String = parseType(param.type);
				if (invalidKeywords.contains(hxName)) {
					hxName = "_" + hxName;
				}
				paramsOutput += '${hxName}:${hxType}';
				if (i < params.length-1) paramsOutput += ", ";

				if (hxType == "va_list" || param.name == null) earlyOut = true; //cant do these types of funcs?
			}

			if (earlyOut) continue;

			outputText += '\n\t@:native("$name")';
			outputText += '\n\tpublic static function $hxName($paramsOutput):${parseType(ret)};';

		}

		outputText += '\n}';
	}


	static function getHxType(t:String) {
		switch(t) {
			case "void": return "Void";
			case "bool": return "Bool";
			case "int64_t" | "size_t" | "long long": return "cpp.Int64";
			case "int" | "int32_t" | "long": return "Int";
			case "int16_t" | "short" | "wchar_t": return "cpp.Int16";
			case "int8_t": return "cpp.Int8";
			case "char": return "cpp.Char";
			case "uint64_t" | "unsigned long long": return "cpp.UInt64";
			case "uint" | "uint32_t" | "unsigned int" | "unsigned long": return "cpp.UInt32";
			case "uint16_t" | "unsigned short": return "cpp.UInt16";
			case "uint8_t" | "unsigned char": return "cpp.UInt8";
			case "float": return "cpp.Float32";
			case "double": return "Float";
			case "intptr_t": return "cpp.RawPointer<Void>";
		}
		if (classList.contains(t)) return t + "Native";
		return t;
	}

	static function parseType(type:Dynamic):String {
		if (type.ptr_to != null) {
			if (type.ptr_to.const == true) {
				if (type.ptr_to.typename != null && type.ptr_to.typename.segments[0].name == "char") return "cpp.ConstCharStar";
				return "cpp.RawConstPointer<" + parseType(type.ptr_to) + ">";
			}
			return "cpp.RawPointer<" + parseType(type.ptr_to) + ">";
		} else if (type.typename != null) {
			return getHxType(type.typename.segments[0].name);
		} else if (type.array_of != null) {
			//if (type.array_of.ptr_to != null) return parseType(type.array_of);
			return "cpp.RawPointer<" + parseType(type.array_of) + ">";
		}
		trace("broken type", type);
		return "unknown";
	}
}