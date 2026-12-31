import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:http/http.dart' as http;

const gold = Color(0xFFD4B77D);
const ink = Color(0xFF202124);
const mutedGold = Color(0xFF927238);
const allAreas = 'جميع المناطق';
const allCities = 'جميع المحافظات';
// Public project settings for KHIDMATAK. RLS protects published records.
// Never put a secret or service_role key here.
const apiUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://frzzqbvxcqwufdyrmnln.supabase.co');
const apiKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: 'sb_publishable_elYwmSuH6FSGjjirlBEC2A_f6mcelmv');

const iconMap = <String, IconData>{
  'ac': Icons.ac_unit_rounded,
  'electric': Icons.lightbulb_outline_rounded,
  'carpentry': Icons.carpenter_rounded,
  'plumbing': Icons.plumbing_rounded,
  'paint': Icons.format_paint_rounded,
  'cleaning': Icons.cleaning_services_rounded,
  'pests': Icons.pest_control_rounded,
  'washer': Icons.local_laundry_service_rounded,
  'more': Icons.grid_view_rounded,
};

class ServiceCategory {
  final String id, name, icon, description;
  const ServiceCategory(this.id, this.name, this.icon, this.description);
  factory ServiceCategory.fromJson(Map<String, dynamic> j) => ServiceCategory(
    j['id'].toString(), j['name'] as String, j['icon'] as String? ?? 'more',
    j['description'] as String? ?? '',
  );
}

class Technician {
  final String id, categoryId, name, province, area, description, details;
  final String? phone, whatsapp, photo;
  final bool demo;
  const Technician({
    required this.id, required this.categoryId, required this.name,
    required this.province, required this.area, required this.description,
    required this.details, this.phone, this.whatsapp, this.photo, this.demo = false,
  });
  factory Technician.fromJson(Map<String, dynamic> j) => Technician(
    id: j['id'].toString(), categoryId: j['category_id'].toString(),
    name: j['name'] as String, province: j['province'] as String,
    area: j['area'] as String, description: j['description'] as String? ?? '',
    details: j['details'] as String? ?? '', phone: j['phone'] as String?,
    whatsapp: j['whatsapp'] as String?, photo: j['photo_url'] as String?,
  );
}

const demoCategories = [
  ServiceCategory('ac', 'التكييف والتبريد', 'ac', 'تركيب وصيانة المكيفات وأجهزة التبريد'),
  ServiceCategory('electric', 'الكهرباء', 'electric', 'تركيب وصيانة التمديدات الكهربائية'),
  ServiceCategory('carpentry', 'النجارة', 'carpentry', 'أعمال الخشب والأبواب والأثاث'),
  ServiceCategory('plumbing', 'السباكة', 'plumbing', 'إصلاح تسربات وتمديدات المياه'),
  ServiceCategory('paint', 'الصباغة', 'paint', 'صباغة الجدران والأسقف'),
  ServiceCategory('cleaning', 'تنظيف المنازل', 'cleaning', 'تنظيف المنازل والمكاتب'),
  ServiceCategory('pests', 'مكافحة الحشرات', 'pests', 'خدمات مكافحة الحشرات المنزلية'),
  ServiceCategory('washer', 'إصلاح الغسالات', 'washer', 'صيانة وإصلاح غسالات الملابس'),
  ServiceCategory('more', 'خدمات أخرى', 'more', 'خدمات منزلية متنوعة'),
];
final demoTechnicians = [
  for (final c in demoCategories)
    for (var i = 0; i < 3; i++)
      Technician(
        id: 'demo-${c.id}-$i', categoryId: c.id, name: 'فني تجريبي ${i+1}',
        province: 'البصرة', area: ['القرنة', 'المدينة', 'الدير'][i],
        description: c.description,
        details: 'هذه بيانات للمعاينة فقط. تضاف خبرة الفني والخدمات الفعلية عند ربط قاعدة البيانات.',
        demo: true,
      ),
];

class Directory {
  static bool get configured => apiUrl.isNotEmpty && apiKey.isNotEmpty;
  static Map<String,String> get headers => {
    'apikey': apiKey,
    if (!apiKey.startsWith('sb_publishable_')) 'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };
  static Uri endpoint(String table, [Map<String,String>? query]) =>
    Uri.parse('${apiUrl.replaceFirst(RegExp(r'/$'), '')}/rest/v1/$table').replace(queryParameters: query);
  static Future<List<Map<String,dynamic>>> getRows(String table, Map<String,String> query) async {
    http.Response r;
    try {
      r = await http.get(endpoint(table, query), headers: headers).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw Exception('$table: ${e.toString().replaceAll(apiKey, "[API key]")}');
    }
    if (r.statusCode != 200) {
      String message = '';
      try {
        final body = jsonDecode(r.body);
        if (body is Map) {
          message = '${body["code"] ?? ""} ${body["message"] ?? ""}';
        }
      } catch (_) {}
      if (message.length > 300) message = message.substring(0,300);
      throw Exception('$table — HTTP ${r.statusCode}\n$message');
    }
    final data = jsonDecode(r.body);
    if (data is! List) throw Exception('$table: unexpected server response');
    return data.map((e) => Map<String,dynamic>.from(e as Map)).toList();
  }
  static Future<void> report(String id, String reason) async {
    final r = await http.post(endpoint('reports'), headers: {...headers, 'Prefer':'return=minimal'},
      body: jsonEncode({'technician_id':id,'reason':reason})).timeout(const Duration(seconds: 15));
    if (r.statusCode < 200 || r.statusCode >= 300) throw Exception('تعذر الإرسال');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(Khidmatak(prefs: prefs));
}

class Khidmatak extends StatefulWidget {
  final SharedPreferences prefs;
  const Khidmatak({super.key, required this.prefs});
  @override State<Khidmatak> createState() => _KhidmatakState();
}
class _KhidmatakState extends State<Khidmatak> {
  late ThemeMode mode;
  late bool onboarded;
  @override void initState() {
    super.initState();
    mode = ThemeMode.values.firstWhere((m)=>m.name==widget.prefs.getString('mode'), orElse:()=>ThemeMode.system);
    onboarded = widget.prefs.getBool('onboarded') ?? false;
  }
  void setMode(ThemeMode m) { setState(()=>mode=m); widget.prefs.setString('mode',m.name); }
  ThemeData theme(Brightness b) {
    final dark=b==Brightness.dark;
    return ThemeData(
      useMaterial3:true, brightness:b,
      colorScheme:ColorScheme.fromSeed(seedColor:gold, brightness:b).copyWith(primary:dark?gold:mutedGold),
      scaffoldBackgroundColor:dark?const Color(0xFF141414):const Color(0xFFF8F9FA),
      cardColor:dark?const Color(0xFF222222):Colors.white,
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
        backgroundColor:ink, foregroundColor:Colors.white,
        disabledBackgroundColor:dark?const Color(0xFF333333):const Color(0xFFE9E9E9),
        disabledForegroundColor:dark?const Color(0xFFAAAAAA):const Color(0xFF777777),
        minimumSize:const Size(0,44),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),
      )),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
        foregroundColor:dark?gold:mutedGold,
        side:BorderSide(color:dark?const Color(0xFF72613F):const Color(0xFFD8CCB4)),
        minimumSize:const Size(0,44),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),
      )),
      appBarTheme:AppBarTheme(backgroundColor:dark?const Color(0xFF141414):const Color(0xFFF8F9FA), centerTitle:true, elevation:0,
        systemOverlayStyle:dark?SystemUiOverlayStyle.light:SystemUiOverlayStyle.dark),
      inputDecorationTheme:InputDecorationTheme(
        filled:true, fillColor:dark?const Color(0xFF252525):Colors.white,
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none),
        contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:13),
      ),
    );
  }
  @override Widget build(BuildContext context) => MaterialApp(
    title:'KHIDMATAK', debugShowCheckedModeBanner:false, locale:const Locale('ar'),
    supportedLocales:const [Locale('ar'),Locale('en')],
    localizationsDelegates:GlobalMaterialLocalizations.delegates,
    theme:theme(Brightness.light), darkTheme:theme(Brightness.dark), themeMode:mode,
    home:onboarded?Home(prefs:widget.prefs,mode:mode,onMode:setMode)
      :Onboarding(onDone:(){widget.prefs.setBool('onboarded',true);setState(()=>onboarded=true);}),
  );
}

class Onboarding extends StatefulWidget {
  final VoidCallback onDone;
  const Onboarding({super.key,required this.onDone});
  @override State<Onboarding> createState()=>_OnboardingState();
}
class _OnboardingState extends State<Onboarding> {
  final controller=PageController();
  int page=0;
  static const items=[
    ('كل خدماتك في مكان واحد','تصفح أقسام التكييف والكهرباء والسباكة والتنظيف والمزيد.',Icons.home_repair_service_rounded),
    ('اختر الفني المناسب','اعرض الفنيين حسب اختصاصهم ومنطقة عملهم.',Icons.location_on_outlined),
    ('تواصل مباشرة','اقرأ تفاصيل الخدمة واتصل بالفني أو تواصل معه عبر واتساب.',Icons.phone_in_talk_rounded),
  ];
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    body:SafeArea(child:Padding(padding:const EdgeInsets.all(24),child:Column(children:[
      Align(alignment:AlignmentDirectional.centerEnd,child:TextButton(onPressed:widget.onDone,child:const Text('تخطي'))),
      const Brand(),
      Expanded(child:PageView.builder(controller:controller,itemCount:items.length,onPageChanged:(v)=>setState(()=>page=v),
        itemBuilder:(context,i)=>Column(mainAxisAlignment:MainAxisAlignment.center,children:[
          Container(width:145,height:145,decoration:BoxDecoration(color:gold.withOpacity(.2),shape:BoxShape.circle),
            child:Icon(items[i].$3,size:72,color:Theme.of(context).colorScheme.primary)),
          const SizedBox(height:32),Text(items[i].$1,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold),textAlign:TextAlign.center),
          const SizedBox(height:12),Text(items[i].$2,textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodyLarge),
        ]))),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:List.generate(items.length,(i)=>AnimatedContainer(
        duration:const Duration(milliseconds:220),width:page==i?24:8,height:8,margin:const EdgeInsets.all(4),
        decoration:BoxDecoration(color:page==i?gold:Colors.grey.shade400,borderRadius:BorderRadius.circular(20))))),
      const SizedBox(height:25),
      SizedBox(width:double.infinity,child:FilledButton(onPressed:page==items.length-1?widget.onDone:()=>controller.nextPage(duration:const Duration(milliseconds:300),curve:Curves.easeOutCubic),child:Text(page==items.length-1?'ابدأ الآن':'التالي'))),
    ]))),
  );
}
class Brand extends StatelessWidget {
  const Brand({super.key});
  @override Widget build(BuildContext context)=>const Directionality(textDirection:TextDirection.ltr,child:Text.rich(
    TextSpan(style:TextStyle(fontSize:25,fontWeight:FontWeight.w900,letterSpacing:.5),children:[
      TextSpan(text:'KHIDMA'),TextSpan(text:'TAK',style:TextStyle(color:mutedGold)),
    ])));
}

class Home extends StatefulWidget {
  final SharedPreferences prefs;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;
  const Home({super.key,required this.prefs,required this.mode,required this.onMode});
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home> {
  int tab=0;
  String province=allCities,area=allAreas,query='';
  final search=TextEditingController();
  late Set<String> favorites;
  List<ServiceCategory> categories=[];
  List<Technician> technicians=[];
  bool loading=true;
  String? error;
  bool get demo=>!Directory.configured;
  @override void initState(){
    super.initState();
    favorites=(widget.prefs.getStringList('favorites')??[]).toSet();
    province=widget.prefs.getString('province')??allCities;
    area=widget.prefs.getString('area')??allAreas;
    load();
  }
  @override void dispose(){search.dispose();super.dispose();}
  Future<void> load() async {
    setState((){loading=true;error=null;});
    try{
      List<ServiceCategory> c;List<Technician> t;
      if(demo){c=demoCategories;t=demoTechnicians;}
      else {
        final results=await Future.wait([
          Directory.getRows('categories',{'select':'id,name,icon,description','active':'eq.true','order':'sort_order.asc'}),
          Directory.getRows('technicians',{'select':'id,category_id,name,province,area,description,details,phone,whatsapp,photo_url','active':'eq.true','order':'name.asc'}),
        ]);
        c=results[0].map(ServiceCategory.fromJson).toList();
        t=results[1].map(Technician.fromJson).toList();
      }
      if(!mounted)return;
      setState((){
        categories=c;technicians=t;loading=false;
        if(!provinces.contains(province))province=allCities;
        if(!areas.contains(area))area=allAreas;
      });
     }catch(e){
      final detail = e.toString().replaceAll(apiKey, '[API key]');
      debugPrint('KHIDMATAK directory error: $detail');
      if(mounted)setState((){loading=false;error=detail;});
    }
  }
  List<String> get provinces=>[allCities,...(technicians.map((t)=>t.province).toSet().toList()..sort())];
  List<String> get areas=>[allAreas,...(technicians.where((t)=>province==allCities||t.province==province).map((t)=>t.area).toSet().toList()..sort())];
  void saveFilters(){
    widget.prefs.setString('province',province);widget.prefs.setString('area',area);
  }
  bool inRegion(Technician t)=>(province==allCities||t.province==province)&&(area==allAreas||t.area==area);
  bool matches(Technician t)=>query.trim().isEmpty||'${t.name} ${t.description} ${categoryName(t.categoryId)} ${t.area}'.contains(query.trim());
  String categoryName(String id){
    for(final c in categories){if(c.id==id)return c.name;}return 'خدمات أخرى';
  }
  void toggleFavorite(String id){
    setState((){if(!favorites.add(id))favorites.remove(id);});
    widget.prefs.setStringList('favorites', favorites.toList());
  }
  void selectTab(int i){if(i!=tab){HapticFeedback.selectionClick();setState(()=>tab=i);}}
  void filterSheet(){
    String p=province,a=area;
    showModalBottomSheet(context:context,showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,localSet){
      final available=[allAreas,...(technicians.where((t)=>p==allCities||t.province==p).map((t)=>t.area).toSet().toList()..sort())];
      if(!available.contains(a))a=allAreas;
      return SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(20,0,20,20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('تصفية حسب المنطقة',style:Theme.of(ctx).textTheme.titleLarge),
        const SizedBox(height:16),
        DropdownButtonFormField<String>(key:ValueKey('province-$p'),value:p,isExpanded:true,decoration:const InputDecoration(labelText:'المحافظة'),
          items:provinces.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),
          onChanged:(s)=>localSet((){p=s??allCities;a=allAreas;})),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(key:ValueKey('area-$p-$a'),value:a,isExpanded:true,decoration:const InputDecoration(labelText:'المنطقة'),
          items:available.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),
          onChanged:(s)=>localSet(()=>a=s??allAreas)),
        const SizedBox(height:16),
        FilledButton(onPressed:(){setState((){province=p;area=a;});saveFilters();Navigator.pop(ctx);},child:const Text('عرض النتائج')),
        TextButton(onPressed:()=>localSet((){p=allCities;a=allAreas;}),child:const Text('إعادة ضبط')),
      ])));
    }));
  }
  Widget regionButton()=>OutlinedButton.icon(onPressed:filterSheet,icon:const Icon(Icons.location_on_outlined),
    label:Text([if(province!=allCities)province,area].join(' • '),maxLines:1,overflow:TextOverflow.ellipsis));
  void details(Technician t)=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>TechnicianDetail(tech:t,
    category:categoryName(t.categoryId),isFavorite:()=>favorites.contains(t.id),onFavorite:()=>toggleFavorite(t.id))));
  Widget techCard(Technician t)=>TechnicianCard(tech:t,category:categoryName(t.categoryId),saved:favorites.contains(t.id),
    onFavorite:()=>toggleFavorite(t.id),onDetail:()=>details(t));
  void openCategory(ServiceCategory c){
    Navigator.push(context,MaterialPageRoute(builder:(_)=>CategoryPage(category:c,technicians:technicians,
      initialProvince:province,initialArea:area,favorites:favorites,onFavorite:toggleFavorite,
      onFilters:(p,a){setState((){province=p;area=a;});saveFilters();})));
  }
  Widget categoriesGrid()=>LayoutBuilder(builder:(context,box){
    final cross=box.maxWidth>=760?5:box.maxWidth>=510?4:3;
    return GridView.builder(physics:const NeverScrollableScrollPhysics(),shrinkWrap:true,itemCount:categories.length,
      gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:cross,crossAxisSpacing:10,mainAxisSpacing:10,mainAxisExtent:116),
      itemBuilder:(context,i){
        final c=categories[i];
        return Material(color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,
          child:InkWell(onTap:()=>openCategory(c),child:Container(padding:const EdgeInsets.all(8),decoration:BoxDecoration(
            border:Border.all(color:Theme.of(context).dividerColor.withOpacity(.13)),borderRadius:BorderRadius.circular(18)),
            child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              Container(width:50,height:50,decoration:BoxDecoration(color:gold.withOpacity(.18),borderRadius:BorderRadius.circular(15)),
                child:Icon(iconMap[c.icon]??Icons.home_repair_service_outlined,color:Theme.of(context).colorScheme.primary,size:29)),
              const SizedBox(height:9),Text(c.name,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:12)),
            ]))));
      });
  });
  Widget homePage()=>ListView(padding:const EdgeInsets.fromLTRB(16,12,16,24),children:[
    if(demo)const DemoNotice(),
    regionButton(),const SizedBox(height:12),
    TextField(controller:search,onChanged:(s)=>setState(()=>query=s),decoration:InputDecoration(hintText:'ابحث عن فني أو خدمة',
      prefixIcon:const Icon(Icons.search_rounded),suffixIcon:query.isEmpty?null:IconButton(onPressed:(){search.clear();setState(()=>query='');},icon:const Icon(Icons.close)))),
    const SizedBox(height:22),
    if(query.trim().isEmpty)...[
      Text('الخدمات المنزلية',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.bold)),
      const SizedBox(height:12),categoriesGrid(),
    ]else...[
      Text('نتائج البحث',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:10),
      if(!technicians.any((t)=>inRegion(t)&&matches(t)))const EmptyState(text:'لا توجد نتائج مطابقة'),
      ...technicians.where((t)=>inRegion(t)&&matches(t)).map(techCard),
    ]
  ]);
  Widget servicesPage()=>ListView(padding:const EdgeInsets.all(16),children:[
    regionButton(),const SizedBox(height:18),categoriesGrid(),
  ]);
  Widget favoritesPage()=>ListView(padding:const EdgeInsets.all(16),children:[
    if(!technicians.any((t)=>favorites.contains(t.id)))const EmptyState(text:'لم تحفظ أي فني بعد. اضغط على القلب لحفظ الفني.'),
    ...technicians.where((t)=>favorites.contains(t.id)).map(techCard),
  ]);
  Widget settingsPage()=>ListView(padding:const EdgeInsets.all(16),children:[
    Text('المظهر',style:Theme.of(context).textTheme.titleMedium),
    for(final m in ThemeMode.values)RadioListTile<ThemeMode>(value:m,groupValue:widget.mode,onChanged:(x){if(x!=null)widget.onMode(x);},
      title:Text({ThemeMode.system:'حسب إعدادات الهاتف',ThemeMode.light:'نهاري',ThemeMode.dark:'ليلي'}[m]!)),
    const Divider(),ListTile(leading:const Icon(Icons.location_on_outlined),title:const Text('المنطقة'),subtitle:Text('$province / $area'),onTap:filterSheet),
    const Divider(),const ListTile(leading:Icon(Icons.info_outline),title:Text('عن خدماتك'),subtitle:Text('دليل للتواصل المباشر مع الفنيين • النسخة التشخيصية الرابعة')),
    ListTile(leading:const Icon(Icons.refresh),title:const Text('تحديث البيانات'),onTap:load),
  ]);
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:tab==0?const Brand():Text(['الرئيسية','الخدمات','المفضلة','الإعدادات'][tab]),actions:[
      IconButton(tooltip:'تحديث البيانات',onPressed:load,icon:const Icon(Icons.refresh_rounded)),
    ]),
    body:loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.cloud_off_rounded,size:42),const SizedBox(height:12),
      const Text('تعذر الاتصال بقاعدة البيانات',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const SizedBox(height:12),
      Container(width:double.infinity,padding:const EdgeInsets.all(12),
        decoration:BoxDecoration(color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(12)),
        child:SelectableText(error!,textDirection:TextDirection.ltr,textAlign:TextAlign.left,style:const TextStyle(fontSize:13))),
      const SizedBox(height:12),
      FilledButton(onPressed:load,child:const Text('إعادة المحاولة')),
      TextButton.icon(icon:const Icon(Icons.copy_rounded),label:const Text('نسخ تفاصيل الخطأ'),
        onPressed:() async {await Clipboard.setData(ClipboardData(text:error!));
          if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ الخطأ')));}),
      const SizedBox(height:8),const Text('الإصدار التشخيصي 4',textAlign:TextAlign.center),
    ]))):IndexedStack(index:tab,children:[homePage(),servicesPage(),favoritesPage(),settingsPage()]),
    bottomNavigationBar:SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(18,6,18,12),child:CircleNav(index:tab,onSelect:selectTab))),
  );
}

class CircleNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const CircleNav({super.key,required this.index,required this.onSelect});
  static const icons=[Icons.home_rounded,Icons.grid_view_rounded,Icons.favorite_border_rounded,Icons.settings_outlined];
  static const labels=['الرئيسية','الخدمات','المفضلة','الإعدادات'];
  @override Widget build(BuildContext context)=>Container(
    height:68,padding:const EdgeInsets.symmetric(horizontal:8),
    decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(40),
      boxShadow:[BoxShadow(color:Colors.black.withOpacity(.15),blurRadius:18,offset:const Offset(0,5))]),
    child:LayoutBuilder(builder:(context,c){
      final slot=c.maxWidth/4;
      final diameter=slot<58?slot-4:56.0;
      return Stack(alignment:Alignment.center,children:[
        AnimatedPositionedDirectional(duration:const Duration(milliseconds:300),curve:Curves.easeInOutCubic,
          start:slot*index+(slot-diameter)/2,top:(68-diameter)/2,width:diameter,height:diameter,
          child:const DecoratedBox(decoration:BoxDecoration(color:gold,shape:BoxShape.circle))),
        Row(children:List.generate(4,(i)=>Expanded(child:Semantics(button:true,selected:i==index,label:labels[i],
          child:Tooltip(message:labels[i],child:GestureDetector(behavior:HitTestBehavior.opaque,onTap:()=>onSelect(i),
            child:SizedBox(height:68,child:Icon(icons[i],size:25,color:i==index?ink:Colors.white70)))))))),
      ]);
    }),
  );
}

class CategoryPage extends StatefulWidget {
  final ServiceCategory category;
  final List<Technician> technicians;
  final String initialProvince,initialArea;
  final Set<String> favorites;
  final ValueChanged<String> onFavorite;
  final void Function(String,String) onFilters;
  const CategoryPage({super.key,required this.category,required this.technicians,required this.initialProvince,
    required this.initialArea,required this.favorites,required this.onFavorite,required this.onFilters});
  @override State<CategoryPage> createState()=>_CategoryPageState();
}
class _CategoryPageState extends State<CategoryPage>{
  late String province,area;
  String query='';
  List<Technician> get all=>widget.technicians.where((t)=>t.categoryId==widget.category.id).toList();
  List<String> get provinces=>[allCities,...(widget.technicians.map((t)=>t.province).toSet().toList()..sort())];
  List<String> get areas=>[allAreas,...(widget.technicians.where((t)=>province==allCities||t.province==province).map((t)=>t.area).toSet().toList()..sort())];
  @override void initState(){super.initState();province=widget.initialProvince;area=widget.initialArea;}
  @override Widget build(BuildContext context){
    final results=all.where((t)=>(province==allCities||t.province==province)&&(area==allAreas||t.area==area)&&'${t.name} ${t.description}'.contains(query.trim())).toList();
    return Scaffold(appBar:AppBar(title:Text(widget.category.name)),body:ListView(padding:const EdgeInsets.all(16),children:[
      if(widget.category.description.isNotEmpty)Text(widget.category.description,style:Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,constraints){
        final provinceField=DropdownButtonFormField<String>(
          value:province,isExpanded:true,
          style:Theme.of(context).textTheme.bodyMedium,
          items:provinces.map((s)=>DropdownMenuItem(value:s,child:Text(s,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
          decoration:const InputDecoration(labelText:'المحافظة',isDense:true),
          onChanged:(s){setState((){province=s??allCities;area=allAreas;});widget.onFilters(province,area);},
        );
        final areaField=DropdownButtonFormField<String>(
          key:ValueKey(province),value:area,isExpanded:true,
          style:Theme.of(context).textTheme.bodyMedium,
          items:areas.map((s)=>DropdownMenuItem(value:s,child:Text(s,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
          decoration:const InputDecoration(labelText:'المنطقة',isDense:true),
          onChanged:(s){setState(()=>area=s??allAreas);widget.onFilters(province,area);},
        );
        return constraints.maxWidth>=320 && MediaQuery.textScalerOf(context).scale(14)<=18
          ? Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Expanded(child:provinceField),const SizedBox(width:8),Expanded(child:areaField)])
          : Column(children:[provinceField,const SizedBox(height:8),areaField]);
      }),
      const SizedBox(height:8),
      TextField(onChanged:(s)=>setState(()=>query=s),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'ابحث عن فني')),
      const SizedBox(height:14),Row(children:[
        Expanded(child:Text('الفنيون المتوفرون',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w700))),
        Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
          decoration:BoxDecoration(color:gold.withOpacity(.18),borderRadius:BorderRadius.circular(12)),
          child:Text('${results.length}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.bold))),
      ]),
      const SizedBox(height:10),
      if(results.isEmpty)const EmptyState(text:'لا يوجد فنيون مطابقون للمنطقة أو البحث.'),
      ...results.map((t)=>TechnicianCard(tech:t,category:widget.category.name,saved:widget.favorites.contains(t.id),
        onFavorite:(){widget.onFavorite(t.id);setState((){});},
        onDetail:() async {
          await Navigator.push(context, MaterialPageRoute(builder:(_)=>TechnicianDetail(tech:t,category:widget.category.name,
              isFavorite:()=>widget.favorites.contains(t.id),onFavorite:()=>widget.onFavorite(t.id))));
          if(mounted)setState((){});
        })),
    ]));
  }
}

class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key});
  @override Widget build(BuildContext context)=>Container(
    margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(10),
    decoration:BoxDecoration(color:gold.withOpacity(.18),borderRadius:BorderRadius.circular(12)),
    child:const Row(children:[Icon(Icons.science_outlined,size:20),SizedBox(width:8),Expanded(child:Text('نسخة تجريبية – بيانات الفنيين للتوضيح فقط.'))]));
}
class EmptyState extends StatelessWidget {
  final String text;
  const EmptyState({super.key,required this.text});
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:50,horizontal:20),child:Column(children:[
    Icon(Icons.search_off_rounded,size:48,color:Theme.of(context).colorScheme.primary),const SizedBox(height:12),Text(text,textAlign:TextAlign.center),
  ]));
}
class Avatar extends StatelessWidget {
  final Technician tech;
  const Avatar({super.key,required this.tech});
  @override Widget build(BuildContext context){
    final fallback=Container(width:64,height:64,color:gold.withOpacity(.16),child:Icon(Icons.person_outline_rounded,size:34,color:Theme.of(context).colorScheme.primary));
    final photo=tech.photo;
    return ClipRRect(borderRadius:BorderRadius.circular(16),child:photo==null||photo.isEmpty?fallback:
      Image.network(photo,width:64,height:64,fit:BoxFit.cover,errorBuilder:(_,__,___)=>fallback));
  }
}
class TechnicianCard extends StatelessWidget {
  final Technician tech;
  final String category;
  final bool saved;
  final VoidCallback onFavorite,onDetail;
  const TechnicianCard({super.key,required this.tech,required this.category,required this.saved,required this.onFavorite,required this.onDetail});
  @override Widget build(BuildContext context)=>Card(
    margin:const EdgeInsets.only(bottom:10),elevation:0,
    color:Theme.of(context).cardColor,surfaceTintColor:Colors.transparent,
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:Theme.of(context).dividerColor.withOpacity(.15))),
    child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Avatar(tech:tech),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tech.name,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold)),
          Text(category,style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w500)),
          const SizedBox(height:4),Row(children:[const Icon(Icons.location_on_outlined,size:15),const SizedBox(width:3),Expanded(child:Text('${tech.province} - ${tech.area}',style:Theme.of(context).textTheme.bodySmall))]),
        ])),
        IconButton(tooltip:saved?'إزالة من المفضلة':'حفظ في المفضلة',onPressed:onFavorite,icon:Icon(saved?Icons.favorite_rounded:Icons.favorite_border_rounded,color:Theme.of(context).colorScheme.primary)),
      ]),
      const SizedBox(height:10),Text(tech.description,maxLines:2,overflow:TextOverflow.ellipsis),
      if(tech.demo)Padding(padding:const EdgeInsets.only(top:3),child:Text('بيانات تجريبية',style:Theme.of(context).textTheme.labelSmall)),
      const Divider(height:18),
      Row(children:[
        Expanded(child:OutlinedButton(onPressed:onDetail,child:const Text('التفاصيل'))),
        const SizedBox(width:8),Expanded(child:FilledButton.icon(onPressed:tech.phone==null||tech.phone!.isEmpty?null:()=>contact(context,tech.phone!,false),
          icon:const Icon(Icons.call_rounded,size:17),label:const Text('اتصال'))),
      ]),
    ])),
  );
}
Future<void> contact(BuildContext context,String raw,bool whatsapp) async {
  final digits=raw.replaceAll(RegExp(r'[^0-9+]'),'');
  if(digits.isEmpty)return;
  String international=digits.replaceAll('+','');
  if(international.startsWith('0'))international='964${international.substring(1)}';
  final uri=whatsapp?Uri.https('wa.me','/$international'):Uri(scheme:'tel',path:digits);
  try{
    if(!await launchUrl(uri,mode:LaunchMode.externalApplication))throw Exception();
  }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح تطبيق التواصل.')));}
}
class TechnicianDetail extends StatefulWidget {
  final Technician tech;
  final String category;
  final bool Function() isFavorite;
  final VoidCallback onFavorite;
  const TechnicianDetail({super.key,required this.tech,required this.category,required this.isFavorite,required this.onFavorite});
  @override State<TechnicianDetail> createState()=>_TechnicianDetailState();
}
class _TechnicianDetailState extends State<TechnicianDetail>{
  Future<void> report() async{
    if(widget.tech.demo||!Directory.configured)return;
    String reason='رقم هاتف غير صحيح';
    final answer=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
      title:const Text('الإبلاغ عن معلومات غير صحيحة'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final v in ['رقم هاتف غير صحيح','الفني لا يقدم الخدمة','معلومات المنطقة خاطئة','معلومات أخرى'])
          RadioListTile<String>(value:v,groupValue:reason,title:Text(v),onChanged:(s)=>update(()=>reason=s??reason)),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,reason),child:const Text('إرسال'))],
    )));
    if(answer==null)return;
    try{await Directory.report(widget.tech.id,answer);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم إرسال البلاغ للمراجعة.')));}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لم يرسل البلاغ. حاول لاحقاً.')));}
  }
  @override Widget build(BuildContext context){
    final t=widget.tech;
    final wa=t.whatsapp;
    return Scaffold(appBar:AppBar(title:const Text('تفاصيل الفني'),actions:[
      IconButton(tooltip:'المفضلة',onPressed:(){widget.onFavorite();setState((){});},icon:Icon(widget.isFavorite()?Icons.favorite:Icons.favorite_border)),
      Builder(builder:(buttonContext)=>IconButton(tooltip:'مشاركة',onPressed:(){final box=buttonContext.findRenderObject() as RenderBox?; Share.share('KHIDMATAK\n${t.name}\n${widget.category}\n${t.province} - ${t.area}\n${t.description}${t.phone==null?'':'\n${t.phone}'}',sharePositionOrigin:box==null?null:box.localToGlobal(Offset.zero)&box.size);},icon:const Icon(Icons.share_outlined))),
    ]),body:ListView(padding:const EdgeInsets.all(20),children:[
      if(t.demo)const DemoNotice(),
      Center(child:Avatar(tech:t)),const SizedBox(height:15),
      Text(t.name,textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
      Text(widget.category,textAlign:TextAlign.center,style:TextStyle(color:Theme.of(context).colorScheme.primary)),
      const SizedBox(height:8),Text('${t.province} - ${t.area}',textAlign:TextAlign.center),
      const SizedBox(height:24),const Text('نبذة عن العمل',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),const SizedBox(height:8),Text(t.description),
      const Divider(height:32),const Text('تفاصيل العمل',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),const SizedBox(height:8),Text(t.details.isEmpty?'لا توجد تفاصيل إضافية.':t.details),
      const Divider(height:32),
      Container(padding:const EdgeInsets.all(16),
        decoration:BoxDecoration(color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(16),
          border:Border.all(color:Theme.of(context).dividerColor.withOpacity(.15))),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('رقم الفني',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),
          const SizedBox(height:10),
          if(t.phone?.isNotEmpty==true)
            Row(children:[
              Expanded(child:Directionality(textDirection:TextDirection.ltr,child:SelectableText(t.phone!,textAlign:TextAlign.center,
                style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w700)))),
              IconButton(tooltip:'نسخ الرقم',icon:const Icon(Icons.copy_rounded,size:19),onPressed:() async {
                await Clipboard.setData(ClipboardData(text:t.phone!));
                if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ الرقم')));
              }),
            ])
          else Text('رقم الهاتف غير متوفر',style:Theme.of(context).textTheme.bodyMedium,textAlign:TextAlign.center),
          const SizedBox(height:14),
          FilledButton.icon(onPressed:t.phone==null||t.phone!.isEmpty?null:()=>contact(context,t.phone!,false),
            icon:const Icon(Icons.phone),label:const Text('اتصال الآن')),
          const SizedBox(height:8),
          FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:const Color(0xFF197746),foregroundColor:Colors.white),
            onPressed:wa==null||wa.isEmpty?null:()=>contact(context,wa,true),icon:const Icon(Icons.chat_outlined),label:const Text('واتساب')),
        ])),
      TextButton.icon(onPressed:t.demo||!Directory.configured?null:report,icon:const Icon(Icons.flag_outlined),label:const Text('الإبلاغ عن معلومات خاطئة')),
    ]));
  }
}
