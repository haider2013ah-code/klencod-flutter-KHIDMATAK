import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher,ImageFilter;
import 'package:flutter/foundation.dart' show kReleaseMode, kIsWeb, defaultTargetPlatform, TargetPlatform, compute, LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:http/http.dart' as http;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

const gold = Color(0xFFD7B978);
const ink = Color(0xFF171B1B);
const mutedGold = Color(0xFF81662C);
const paper = Color(0xFFF6F5F1);
const night = Color(0xFF111514);
const darkSurface = Color(0xFF202524);
const appFont='Tajawal';

// One medium-size visual system, shared by the directory and settings.
// Respect the system text scaler; use layout reflow rather than shrinking text.
class DirectoryUi {
  static const double body=14,small=12,title=16,heading=20,
    serviceLabel=12.5,navLabel=11,icon=22,navIcon=24,
    panelRadius=16,serviceRadius=15,serviceIcon=30,controlHeight=46,gap=9,
    homeGap=7,homeBottomInset=12,pageInset=16,contentWidth=720,navWidth=600;
  static int gridColumns(double width,double scaledLabel){
    if(width<230||(scaledLabel>16&&width<2*(scaledLabel*4.6+10)+gap))return 1;
    if(scaledLabel>16)return width>=600?3:2;
    if(width<310)return 2;
    if(width>=510)return 4;
    return 3;
  }
  static double searchGridHeight(double scaledLabel){
    final required=40.0+12+6+2*scaledLabel*1.32+4;
    return required>97.0?required:97.0;
  }
  static double homeGridHeight({required double availableHeight,
    required int rows,required double scaledLabel}){
    // Leave room for two fully scaled lines, the icon, padding and rounding.
    // On short screens or large text, prefer scrolling to undersized cards.
    final minimum=serviceIcon+6+4+2*scaledLabel*1.32+3;
    final maximum=minimum>84.0?minimum:84.0;
    final fit=(availableHeight-(rows-1)*homeGap)/rows;
    return fit.clamp(minimum,maximum).toDouble();
  }
}
class DirectoryContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const DirectoryContent({super.key,required this.child,this.maxWidth=DirectoryUi.contentWidth});
  @override Widget build(BuildContext context)=>Align(
    alignment:Alignment.topCenter,heightFactor:1,
    child:ConstrainedBox(constraints:BoxConstraints(maxWidth:maxWidth),
      child:SizedBox(width:double.infinity,child:child)),
  );
}

// Let the existing themed app backdrop paint behind Android system bars.
// SafeArea and AppBar protect the controls; keep explicit colors elsewhere.
bool _androidEdgeToEdge=false;
SystemUiOverlayStyle themedSystemBars(Brightness brightness,Color background){
  final dark=brightness==Brightness.dark;
  final barColor=_androidEdgeToEdge?Colors.transparent:background;
  return SystemUiOverlayStyle(
    statusBarColor:barColor,statusBarIconBrightness:dark?Brightness.light:Brightness.dark,
    statusBarBrightness:dark?Brightness.dark:Brightness.light,
    systemStatusBarContrastEnforced:false,
    systemNavigationBarColor:barColor,systemNavigationBarDividerColor:barColor,
    systemNavigationBarIconBrightness:dark?Brightness.light:Brightness.dark,
    systemNavigationBarContrastEnforced:false,
  );
}

// Shared adaptive palette. Gold is the brand accent, not the background of
// every surface; light mode uses warm ivory and dark mode uses charcoal.
bool isNight(BuildContext context)=>Theme.of(context).brightness==Brightness.dark;
Color accentColor(BuildContext context)=>isNight(context)?gold:mutedGold;
Color accentWash(BuildContext context)=>isNight(context)
    ?gold.withOpacity(.14):const Color(0xFFF3E9D2);
Color controlSurface(BuildContext context)=>isNight(context)
    ?const Color(0xD9181C1C):const Color(0xF5FFFFFF);
Color controlInk(BuildContext context)=>isNight(context)
    ?const Color(0xFFF5F4EF):ink;


Color categoryTone(String id) => const <String, Color>{
  'ac': Color(0xFF356D98),
  'electric': Color(0xFF99701F),
  'carpentry': Color(0xFF9B633A),
  'plumbing': Color(0xFF377D82),
  'paint': Color(0xFFB56863),
  'cleaning': Color(0xFF42816D),
  'pests': Color(0xFF907143),
  'washer': Color(0xFF716499),
  'more': Color(0xFF69736F),
  'cameras': Color(0xFF426F93),
  'networks': Color(0xFF3E7F93),
  'solar': Color(0xFFA37B2D),
  'construction': Color(0xFFA06C46),
  'metalwork': Color(0xFF657881),
  'moving': Color(0xFF6C68A0),
  'gardening': Color(0xFF3E8556),
  'locksmith': Color(0xFF886A4E),
}[id] ?? mutedGold;

Color serviceColor(BuildContext context,String id){
  final tone=categoryTone(id);
  return Theme.of(context).brightness==Brightness.dark
      ? Color.lerp(tone,Colors.white,.35)! : tone;
}
// Decode to a bounded, rounded physical-pixel width. CachedNetworkImage
// keeps original bytes on disk using the stable URL, allowing a larger decode
// in the gallery viewer without making a second thumbnail download.
int mediaDecodeWidth(BuildContext context,double logicalWidth,{required int min,required int max}){
  final physical=logicalWidth.isFinite&&logicalWidth>0
      ?logicalWidth*MediaQuery.of(context).devicePixelRatio:max.toDouble();
  final bounded=physical.clamp(min.toDouble(),max.toDouble()).toDouble();
  return ((bounded/64).ceil()*64).clamp(min,max).toInt();
}
Color borderColor(BuildContext context)=>Theme.of(context).brightness==Brightness.dark
    ?const Color(0xFF343A37):const Color(0xFFE8E5DB);
Color subtleText(BuildContext context)=>Theme.of(context).brightness==Brightness.dark
    ?const Color(0xFFB6BEB9):const Color(0xFF646A66);
BoxDecoration panelDecoration(BuildContext context,{double radius=18})=>BoxDecoration(
  color:Theme.of(context).cardColor,
  borderRadius:BorderRadius.circular(radius),
  border:Border.all(color:borderColor(context)),
);
const allAreas = 'جميع المناطق';
// The first service coverage is North Basra, rather than all of Iraq.
// Keep the original database province and area columns for future expansion.
const northBasraTitle = 'شمال البصرة';
const northBasraAreas = <String>[
  'القرنة','المدينة','الدير','بني منصور','الثغر','الهوير',
];
const regionOptions = <String>[allAreas,...northBasraAreas];
String normalizeRegion(String value)=>value.trim()
  .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'),'')
  .replaceAll(RegExp(r'[أإآ]'),'ا').replaceAll('ة','ه')
  .replaceAll(RegExp(r'\s+'),' ');
bool isBasraProvince(String value){
  final name=normalizeRegion(value).replaceFirst(RegExp(r'^محافظه +'),'');
  return name=='البصره'||name=='بصره'||name=='شمال البصره';
}
String? northBasraArea(String value){
  final name=normalizeRegion(value).replaceFirst(RegExp(r'^(قضاء|ناحيه) +'),'');
  for(final area in northBasraAreas){
    if(name==normalizeRegion(area))return area;
  }
  // Accept common alternative spellings without including other districts.
  const aliases=<String,String>{
    'قرنه':'القرنة','مدينه':'المدينة','دير':'الدير',
    'بنى منصور':'بني منصور','بنيمنصور':'بني منصور',
    'ثغر':'الثغر','هوير':'الهوير',
  };
  return aliases[name];
}
bool isNorthBasraRegion(String province,String area)=>
  isBasraProvince(province)&&northBasraArea(area)!=null;
String validRegionFilter(String? value)=>northBasraArea(value??'')??allAreas;
String regionLabel(String area)=>area==allAreas?northBasraTitle:'$northBasraTitle • $area';
// Internal release counter for the optional in-app update check.
// Increase both values when publishing the next build (8.1 => 801).
const appVersion = '8.40';
const appReleaseBuild = 840;
const officialSiteUrl = 'https://khidmatak.auroraheart256.chatgpt.site/';
const officialPrivacyUrl = 'https://khidmatak.auroraheart256.chatgpt.site/privacy/';
// Public administrative contact specifically provided for technician applications.
const adminWhatsApp = '9647700532376';
// The owner approved this same public number for developer inquiries.
const developerWhatsApp = '9647700532376';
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
  'cameras': Icons.videocam_rounded,
  'networks': Icons.router_rounded,
  'solar': Icons.solar_power_rounded,
  'construction': Icons.construction_rounded,
  'metalwork': Icons.handyman_rounded,
  'moving': Icons.local_shipping_rounded,
  'gardening': Icons.yard_rounded,
  'locksmith': Icons.key_rounded,
};

// Stable group keys are shared with the administration dashboard and SQL.
const serviceGroups=<String,String>{
  'maintenance':'الصيانة المنزلية',
  'building':'البناء والتشطيبات',
  'technology':'التكنولوجيا والطاقة',
  'homecare':'العناية بالمنزل',
  'general':'الخدمات العامة',
};
const groupMarks=<String,IconData>{
  'maintenance':Icons.build_circle_outlined,
  'building':Icons.construction_rounded,
  'technology':Icons.router_rounded,
  'homecare':Icons.cleaning_services_rounded,
  'general':Icons.grid_view_rounded,
};
const defaultCategoryGroups=<String,String>{
  'ac':'maintenance',
  'electric':'maintenance',
  'plumbing':'maintenance',
  'washer':'maintenance',
  'carpentry':'building',
  'paint':'building',
  'construction':'building',
  'metalwork':'building',
  'cameras':'technology',
  'networks':'technology',
  'solar':'technology',
  'cleaning':'homecare',
  'pests':'homecare',
  'gardening':'homecare',
  'moving':'general',
  'locksmith':'general',
  'more':'general',
};
// Common local spellings help users find an existing service without
// changing category IDs or adding invented services to the directory.
const serviceSearchAliases=<String,String>{
  'ac':'سبلت سبلتات مكيف مكيفات تبريد تكييف تكيف تكييفات تصليح سبلت',
  'electric':'كهربائي كهرباء كهربائيات تأسيس كهرباء إنارة اناره',
  'plumbing':'سباك سباكة صحيات صحي مجاري ماء مياه تسليك',
  'carpentry':'نجار نجارة خشب أبواب ابواب مطابخ',
  'paint':'صباغ صبغ صباغة دهان دهانات',
  'cleaning':'تنظيف منظف تنظيف بيوت منازل',
  'pests':'حشرات مبيدات رش مكافحة حشرات',
  'washer':'غسالة غسالات مغسلة تصليح غسالات',
  'cameras':'كامرات كاميرات كاميرا كامرة مراقبة سي سي تي في cctv',
  'networks':'شبكات انترنت إنترنت نت واي فاي راوتر',
  'solar':'شمسي شمسية الواح ألواح طاقة شمسية',
  'construction':'بناء مقاول ترميم تشطيبات',
  'metalwork':'حداد حدادة لحام حديد',
  'moving':'نقل اثاث عفش',
  'gardening':'حدائق بستان زراعة تنسيق حدائق',
  'locksmith':'قفل اقفال أقفال مفاتيح مفتاح',
};
String directorySearchText(String value)=>normalizeRegion(value)
  .toLowerCase().replaceAll('ى','ي').replaceAll('ؤ','و').replaceAll('ئ','ي');
List<String> directorySearchTerms(String value)=>directorySearchText(value)
  .split(RegExp(r'\s+')).where((term)=>term.isNotEmpty).toList();
String categorySearchKeywords(ServiceCategory c)=>
  '${c.name} ${c.description} ${serviceGroups[c.group]??''} '
  '${serviceSearchAliases[c.id]??serviceSearchAliases[c.icon]??''}';
const defaultHomeRanks=<String,int>{
  'ac':1,
  'electric':2,
  'carpentry':3,
  'plumbing':4,
  'cameras':5,
  'paint':6,
  'cleaning':7,
  'washer':8,
  'networks':9,
  'metalwork':10,
  'pests':11,
};

class ServiceCategory {
  final String id, name, icon, description;
  final String? groupCode;
  final int? homeRank;
  const ServiceCategory(this.id, this.name, this.icon, this.description,{this.groupCode,this.homeRank});
  String get group=>serviceGroups.containsKey(groupCode)?groupCode!:
      defaultCategoryGroups[id]??defaultCategoryGroups[icon]??'general';
  // Zero is an explicit choice to hide from Home, not a missing value.
  int get rank=>homeRank??defaultHomeRanks[id]??0;
  factory ServiceCategory.fromJson(Map<String, dynamic> j) => ServiceCategory(
    j['id'].toString(), j['name'] as String, j['icon'] as String? ?? 'more',
    j['description'] as String? ?? '',
    groupCode:j['group_code'] as String?,
    homeRank:int.tryParse('${j['home_rank']}'),
  );
}

const adLimitPerPlacement = 12;
const adWideRatio = 3.0;
const adFooterHeight = 28.0;

class BannerAd {
  final String id,title,subtitle,placement;
  final String? imageUrl,targetUrl;
  final bool imageOnly;
  const BannerAd({required this.id,required this.title,required this.subtitle,
    this.imageUrl,this.targetUrl,this.imageOnly=false,this.placement='slider'});
  factory BannerAd.fromJson(Map<String,dynamic> j)=>BannerAd(
    id:j['id'].toString(),title:j['title'] as String,
    subtitle:j['subtitle'] as String? ?? '',imageUrl:j['image_url'] as String?,
    targetUrl:j['target_url'] as String?,imageOnly:j['image_only']==true,placement:j['placement'] as String? ?? 'slider',
  );
  Uri? get target {
    final u=Uri.tryParse(targetUrl??'');
    return u!=null&&u.scheme=='https'&&u.host.isNotEmpty&&u.userInfo.isEmpty?u:null;
  }
  Uri? get image {
    final u=Uri.tryParse(imageUrl??'');
    return u!=null&&u.scheme=='https'&&u.host.isNotEmpty&&u.userInfo.isEmpty?u:null;
  }
}
// The in-app inbox merges public announcements with locally constructed
// update and private application notices. The public table cannot create
// a private action or contain the owner's secret tracking capability.
class AppNotice {
  final String id,title,message,kind;
  final DateTime? createdAt;
  final String? trackingCode;
  const AppNotice({required this.id,required this.title,required this.message,
    required this.kind,this.createdAt,this.trackingCode});
  factory AppNotice.fromJson(Map<String,dynamic> j)=>AppNotice(
    id:j['id'].toString(),title:j['title'] as String,message:j['message'] as String,
    kind:const ['alert','offer','announcement'].contains(j['kind'])?j['kind'] as String:'announcement',
    createdAt:DateTime.tryParse(j['created_at']?.toString()??'')?.toLocal(),
  );
  String get label=>switch(kind){
    'update'=>'تحديث التطبيق','application'=>'طلب الانضمام','alert'=>'تنبيه','offer'=>'عرض',_=>'إعلان',
  };
  IconData get icon=>switch(kind){
    'update'=>Icons.system_update_alt_rounded,'application'=>Icons.assignment_turned_in_outlined,
    'alert'=>Icons.info_outline_rounded,'offer'=>Icons.local_offer_outlined,_=>Icons.campaign_outlined,
  };
}
class NoticeInbox {
  final List<AppNotice> items;
  final Set<String> readIds;
  final bool loading,failed;
  const NoticeInbox({this.items=const [],this.readIds=const <String>{},this.loading=false,this.failed=false});
  int get unread=>items.where((n)=>!readIds.contains(n.id)).length;
}
class Technician {
  final String id, categoryId, name, province, area, description, details;
  final String? phone, whatsapp, photo;
  final List<String> portfolio;
  final bool demo,featured;
  const Technician({
    required this.id, required this.categoryId, required this.name,
    required this.province, required this.area, required this.description,
    required this.details, this.phone, this.whatsapp, this.photo, this.demo = false, this.featured = false,
    this.portfolio = const [],
  });
  factory Technician.fromJson(Map<String, dynamic> j) => Technician(
    id: j['id'].toString(), categoryId: j['category_id'].toString(),
    name: j['name'] as String, province: isBasraProvince(j['province'] as String)?'البصرة':(j['province'] as String),
    area: northBasraArea(j['area'] as String)??(j['area'] as String), description: j['description'] as String? ?? '',
    details: j['details'] as String? ?? '', phone: j['phone'] as String?,
    whatsapp: j['whatsapp'] as String?, photo: j['photo_url'] as String?,
    featured: j['featured']==true,portfolio:portfolioImages(j['portfolio_urls']),
  );
  static List<String> portfolioImages(dynamic value){
    if(value is! List)return const [];
    final urls=<String>{};
    for(final item in value.whereType<String>()){
      final url=item.trim();final uri=Uri.tryParse(url);
      if(url.length<=2048&&!RegExp(r'\s').hasMatch(url)&&uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&uri.userInfo.isEmpty){
        urls.add(url);
        if(urls.length==6)break;
      }
    }
    return urls.toList(growable:false);
  }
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
  ServiceCategory('cameras', 'كاميرات المراقبة', 'cameras', 'تركيب وصيانة كاميرات المراقبة وأنظمة التسجيل'),
  ServiceCategory('networks', 'الإنترنت والشبكات', 'networks', 'تمديد وصيانة شبكات الإنترنت والواي فاي وأجهزة الراوتر'),
  ServiceCategory('solar', 'الطاقة الشمسية', 'solar', 'تركيب وصيانة منظومات الطاقة الشمسية والبطاريات والمحولات'),
  ServiceCategory('construction', 'البناء والترميم', 'construction', 'أعمال البناء والترميم والصيانة العامة للمباني'),
  ServiceCategory('metalwork', 'الحدادة والألمنيوم', 'metalwork', 'تصنيع وتركيب وصيانة الأبواب والشبابيك والحديد والألمنيوم'),
  ServiceCategory('moving', 'نقل الأثاث', 'moving', 'نقل وتحميل وترتيب الأثاث والممتلكات المنزلية'),
  ServiceCategory('gardening', 'تنسيق الحدائق', 'gardening', 'تنسيق وصيانة الحدائق والعناية بالنباتات والمساحات الخضراء'),
  ServiceCategory('locksmith', 'الأقفال والمفاتيح', 'locksmith', 'تركيب وإصلاح الأقفال وتبديل ونسخ المفاتيح'),
];
final demoTechnicians = [
  // Keep the original demo sample only. New categories have no invented technicians.
  for (final c in demoCategories.take(9))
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
  static bool get configured {
    final url=Uri.tryParse(apiUrl);
    if(url==null||url.scheme!='https'||url.host.isEmpty||url.userInfo.isNotEmpty||
        url.hasQuery||url.hasFragment||apiKey.isEmpty)return false;
    // The distributed app may use a publishable key or legacy anon JWT only.
    // A project secret or service_role JWT must never be embedded or sent.
    if(apiKey.startsWith('sb_publishable_'))return true;
    try{
      final parts=apiKey.split('.');
      if(parts.length!=3)return false;
      final payload=jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return payload is Map&&payload['role']=='anon';
    }catch(_){return false;}
  }
  static Map<String,String> get headers => {
    'apikey': apiKey,
    if (!apiKey.startsWith('sb_publishable_')) 'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };
  static Uri endpoint(String table, [Map<String,String>? query]) =>
    Uri.parse('${apiUrl.replaceFirst(RegExp(r'/$'), '')}/rest/v1/$table').replace(queryParameters: query);
  // Close the request's client even after the response deadline. Retry only
  // public directory reads, never mutations, authorization or rate limits.
  static Future<http.Response> _read(Uri uri,Duration timeout,{bool countExact=false}) async{
    final client=http.Client();
    try{
      return await client.get(uri,headers:{...headers,if(countExact)'Prefer':'count=exact'}).timeout(timeout);
    }finally{
      client.close();
    }
  }
  static bool _temporaryNetworkError(Object e)=>
    e is TimeoutException||e is http.ClientException;
  static bool _temporaryServerError(int status)=>
    status==502||status==503||status==504;

  static Future<http.Response> _readRows(Uri uri,{required bool retryTransient,Duration? requestTimeout,bool countExact=false}) async{
    for(var attempt=0;;attempt++){
      try{
        final response=await _read(uri,requestTimeout??Duration(seconds:retryTransient?25:30),countExact:countExact);
        if(!retryTransient||attempt!=0||!_temporaryServerError(response.statusCode))return response;
      }catch(e){
        if(!retryTransient||attempt!=0||!_temporaryNetworkError(e))rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds:500));
    }
  }

  static Future<List<Map<String,dynamic>>> getRows(String table, Map<String,String> query,
      {bool retryTransient=false,Duration? requestTimeout,bool countExact=false,
      void Function(String?)? onContentRange}) async {
    http.Response r;
    try {
      r = await _readRows(endpoint(table,query),retryTransient:retryTransient,
        requestTimeout:requestTimeout,countExact:countExact);
    } catch (e) {
      throw Exception('$table: ${e.toString().replaceAll(apiKey, "[API key]")}');
    }
    if (r.statusCode == 429 || r.statusCode == 420) throw const DirectoryRateLimited();
    if (r.statusCode != 200 && !(countExact&&r.statusCode==206)) {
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
    onContentRange?.call(r.headers['content-range']);
    return data.map((e) => Map<String,dynamic>.from(e as Map)).toList();
  }
  // Read only a bounded page per request. A stable unique tie-breaker avoids
  // duplicate names causing an ambiguous order. Keep the existing complete
  // offline directory, but never rely on the server's default row limit.
  static Future<List<Map<String,dynamic>>> pagedRows(String table,Map<String,String> query) async{
    const pageSize=150;
    const maxRows=12000;
    final result=<Map<String,dynamic>>[];
    final seen=<String>{};
    var offset=0;
    final deadline=DateTime.now().add(const Duration(seconds:70));
    while(true){
      if(DateTime.now().isAfter(deadline))throw TimeoutException('Directory paging timed out');
      // A tiny directory often fits in a single page. Ask for the exact
      // count only on page one to avoid an extra empty-page HTTP round trip.
      // Continue normal paging if the count is absent, partial or malformed.
      String? firstRange;
      final page=await getRows(table,{...query,'limit':'$pageSize','offset':'$offset'},
        retryTransient:true,countExact:offset==0,onContentRange:(value)=>firstRange=value);
      if(page.isEmpty)return result;
      if(result.length+page.length>maxRows)throw const FormatException('Directory exceeds supported snapshot size');
      for(final row in page){
        final id=row['id']?.toString();
        if(id==null||!seen.add(id))throw const FormatException('Directory changed during paging');
        result.add(row);
      }
      if(offset==0){
        final range=RegExp(r'^0-(\d+)/(\d+)$').firstMatch(firstRange??'');
        if(range!=null&&int.tryParse(range.group(1)!)==page.length-1&&
            int.tryParse(range.group(2)!)==page.length)return result;
      }
      offset+=page.length;
      // Do not assume the API maximum is at least pageSize.
      // An empty page confirms there are no more rows.
    }
  }
  static Future<String?> revision({Duration timeout=const Duration(seconds:5)}) async{
    // The revision is an optimization, not the directory itself. If its
    // probe fails temporarily, fetch the actual public rows instead.
    http.Response r;
    try{
      r=await _read(endpoint('rpc/khidmatak_directory_revision'),timeout);
    }catch(e){
      if(_temporaryNetworkError(e))return null;
      rethrow;
    }
    if(r.statusCode==429||r.statusCode==420)throw const DirectoryRateLimited();
    if(_temporaryServerError(r.statusCode))return null;
    if(r.statusCode!=200){
      // A project which has not installed V8.14 can still load the directory.
      try{
        final error=jsonDecode(r.body);
        if(r.statusCode==404&&error is Map&&error['code']=='PGRST202')return null;
      }catch(_){}
      throw Exception('Directory revision HTTP ${r.statusCode}');
    }
    final value=jsonDecode(r.body);
    if(value is! String||!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(value)){
      throw const FormatException('Invalid directory revision');
    }
    return value;
  }
  static Future<List<Map<String,dynamic>>> categoryRows() async {
    const fields='id,name,icon,description';
    final optional=<String>['group_code','home_rank'];
    // Read optional columns on newer databases. Preserve older databases and
    // old offline snapshots while retaining strict access/network errors.
    while(true){
      try{
        return await pagedRows('categories',{
          'select':<String>[fields,...optional].join(','),
          'active':'eq.true','order':'sort_order.asc,id.asc',
        });
      }catch(e){
        final message=e.toString();
        if(!(message.contains('42703')||message.contains('PGRST204')))rethrow;
        final missing=optional.where((name)=>message.contains(name)).toList();
        if(missing.isEmpty)rethrow;
        optional.removeWhere(missing.contains);
      }
    }
  }
  static Future<List<Map<String,dynamic>>> technicianRows() async {
    const fields='id,category_id,name,province,area,description,details,phone,whatsapp,photo_url';
    final optional=<String>['featured','portfolio_urls'];
    // Retry only for the two optional columns when the older server schema
    // is missing them. Keep featured sorting if the gallery has not been added.
    while(true){
      try {
        final rows=await pagedRows('technicians',{
          'select':<String>[fields,...optional].join(','),'active':'eq.true',
          'province':'in.(البصرة,البصره,بصرة,بصره,محافظة البصرة,محافظة البصره,شمال البصرة,شمال البصره)',
          'order':optional.contains('featured')?'featured.desc,name.asc,id.asc':'name.asc,id.asc',
        });
        return rows.where((row)=>row['province'] is String&&row['area'] is String&&
          isNorthBasraRegion(row['province'] as String,row['area'] as String)).toList();
      } catch (e) {
        final message=e.toString();
        if(!(message.contains('42703')||message.contains('PGRST204')))rethrow;
        final missing=optional.where((name)=>message.contains(name)).toList();
        if(missing.isEmpty)rethrow;
        optional.removeWhere(missing.contains);
      }
    }
  }
  static Future<void> report(String id, String reason) async {
    final r = await http.post(endpoint('reports'), headers: {...headers, 'Prefer':'return=minimal'},
      body: jsonEncode({'technician_id':id,'reason':reason})).timeout(const Duration(seconds: 15));
    if(r.statusCode==429||r.statusCode==420)throw const DirectoryRateLimited();
    if (r.statusCode < 200 || r.statusCode >= 300) throw Exception('تعذر الإرسال');
  }
}

class DirectoryRateLimited implements Exception {
  const DirectoryRateLimited();
  @override String toString()=>'HTTP 429: rate limited';
}

// The cache contains only the same public rows already shown in the directory.
// An entire directory snapshot is saved together, so categories and technicians
// cannot come from two separate refreshes. The project URL scopes saved data.
class CachedPayload {
  final DateTime savedAt;
  final Map<String,dynamic> data;
  const CachedPayload(this.savedAt,this.data);
}
class LocalDataCache {
  final SharedPreferences prefs;
  LocalDataCache(this.prefs);
  static const directoryLifetime=Duration(days:7);
  static const adsLifetime=Duration(days:1);
  String key(String name)=>'khidmatak.cache.v1.$apiUrl.$name';
  static bool fresh(DateTime? time,Duration lifetime){
    if(time==null)return false;
    final age=DateTime.now().difference(time);
    return age>=const Duration(minutes:-5)&&age<=lifetime;
  }
  CachedPayload? read(String name,{Duration? lifetime}){
    try{
      final raw=prefs.getString(key(name));
      if(raw==null)return null;
      final decoded=jsonDecode(raw) as Map<String,dynamic>;
      final time=DateTime.parse(decoded['saved_at'] as String);
      if(lifetime!=null&&!fresh(time,lifetime)){
        unawaited(clear(name));return null;
      }
      return CachedPayload(time,Map<String,dynamic>.from(decoded['data'] as Map));
    }catch(_){return null;}
  }
  Future<void> clear(String name) async{
    try{await prefs.remove(key(name));}catch(_){}
  }
  static bool accessDenied(Object error){
    final message=error.toString();
    return message.contains('HTTP 401')||message.contains('HTTP 403');
  }
  static List<Map<String,dynamic>> rows(dynamic value)=>
    (value as List).map((row)=>Map<String,dynamic>.from(row as Map)).toList();
  Future<void> write(String name,Map<String,dynamic> data,DateTime savedAt) async{
    try{
      final raw=jsonEncode({'saved_at':savedAt.toUtc().toIso8601String(),'data':data});
      // Avoid placing unbounded server responses into preferences. The live
      // directory remains usable even if local storage is full or unavailable.
      if(utf8.encode(raw).length>4*1024*1024){
        await prefs.remove(key(name));
        return;
      }
      if(!await prefs.setString(key(name),raw))AppHealth.record('cache_write');
    }catch(_){AppHealth.record('cache_write');}
  }
}
// In-memory indexes for an immutable, region-scoped directory snapshot.
// No extra HTTP calls or persisted search terms. Preserve the published
// featured/name ordering. Normalize each technician's search text lazily
// on the first search instead of doing it again after every keypress.
class DirectoryIndex {
  final Map<String,ServiceCategory> _categories=<String,ServiceCategory>{};
  final Map<String,Technician> _technicians=<String,Technician>{};
  final Map<String,String> _categoryText=<String,String>{};
  final Map<String,String> _technicianText=<String,String>{};
  final List<Technician> _all=<Technician>[];
  final Map<String,List<Technician>> _byRegion=<String,List<Technician>>{};
  final Map<String,List<Technician>> _byCategory=<String,List<Technician>>{};
  final Map<String,String> _regionByTechnician=<String,String>{};
  final Map<String,Map<String,int>> _counts=<String,Map<String,int>>{};
  String? _lastRegion,_lastRegionQuery,_lastCategory,_lastCategoryArea,_lastCategoryQuery;
  List<Technician> _lastRegionResults=const <Technician>[];
  List<Technician> _lastCategoryResults=const <Technician>[];
  String? _lastBroaderArea,_lastBroaderQuery;
  bool _lastBroaderMatch=false;
  DirectoryIndex(List<ServiceCategory> categories,List<Technician> technicians){
    for(final category in categories){
      _categories[category.id]=category;
      _categoryText[category.id]=directorySearchText(categorySearchKeywords(category));
    }
    for(final tech in technicians){
      final region=northBasraArea(tech.area);
      if(region==null)continue;
      _technicians[tech.id]=tech;
      _all.add(tech);
      _regionByTechnician[tech.id]=region;
      _byRegion.putIfAbsent(region,()=> <Technician>[]).add(tech);
      _byCategory.putIfAbsent(tech.categoryId,()=> <Technician>[]).add(tech);
      for(final scope in [allAreas,region]){
        _counts.putIfAbsent(scope,()=> <String,int>{})
          .update(tech.categoryId,(value)=>value+1,ifAbsent:()=>1);
      }
    }
  }
  ServiceCategory? category(String id)=>_categories[id];
  Technician? technician(String id)=>_technicians[id];
  List<Technician> regionEntries(String area)=>area==allAreas?_all:(_byRegion[area]??const <Technician>[]);
  List<Technician> categoryEntries(String id)=>_byCategory[id]??const <Technician>[];
  Map<String,int> countsFor(String area)=>_counts[area]??const <String,int>{};
  bool inRegion(Technician tech,String area)=>area==allAreas||_regionByTechnician[tech.id]==area;
  bool matchesCategory(ServiceCategory category,List<String> terms){
    if(terms.isEmpty)return true;
    final text=_categoryText[category.id]??'';
    return terms.every((term)=>text.contains(term));
  }
  bool matchesTechnician(Technician tech,List<String> terms){
    if(terms.isEmpty)return true;
    final category=_categoryText[tech.categoryId]??'';
    String? person;
    for(final term in terms){
      if(category.contains(term))continue;
      person??=_technicianText.putIfAbsent(tech.id,()=>
        directorySearchText('فني ${tech.name} ${tech.description} ${tech.area}'));
      if(!person.contains(term))return false;
    }
    return true;
  }
  // Keep only the most recent query for each entry point. Rebuilding on a
  // favorite toggle, ad update, tab change, or pagination does not rescan it.
  List<Technician> searchRegion(String area,List<String> terms){
    final query=terms.join(' ');
    if(_lastRegion==area&&_lastRegionQuery==query)return _lastRegionResults;
    final entries=regionEntries(area);
    _lastRegionResults=terms.isEmpty?entries:entries.where((t)=>matchesTechnician(t,terms)).toList();
    _lastRegion=area;_lastRegionQuery=query;
    return _lastRegionResults;
  }
  bool hasBroaderMatch(String area,List<String> terms){
    if(area==allAreas||terms.isEmpty)return false;
    final query=terms.join(' ');
    if(_lastBroaderArea==area&&_lastBroaderQuery==query)return _lastBroaderMatch;
    _lastBroaderMatch=_all.any((t)=>!inRegion(t,area)&&matchesTechnician(t,terms));
    _lastBroaderArea=area;_lastBroaderQuery=query;
    return _lastBroaderMatch;
  }
  List<Technician> searchCategory(String id,String area,List<String> terms){
    final query=terms.join(' ');
    if(_lastCategory==id&&_lastCategoryArea==area&&_lastCategoryQuery==query)return _lastCategoryResults;
    final entries=categoryEntries(id);
    _lastCategoryResults=area==allAreas&&terms.isEmpty?entries:
      entries.where((t)=>inRegion(t,area)&&matchesTechnician(t,terms)).toList();
    _lastCategory=id;_lastCategoryArea=area;_lastCategoryQuery=query;
    return _lastCategoryResults;
  }
}
class DirectorySnapshot {
  final List<ServiceCategory> categories;
  final List<Technician> technicians;
  final DateTime? updatedAt;
  final bool cached;
  final String? revision;
  DirectoryIndex? _index;
  DirectorySnapshot(this.categories,this.technicians,this.updatedAt,{this.cached=false,this.revision});
  DirectoryIndex get index=>_index??=DirectoryIndex(categories,technicians);
  Technician? technician(String id)=>index.technician(id);
  // A newer timestamp or cached status is not a change to the actual data.
  DirectorySnapshot withStatus(DateTime? time,{required bool cached,required String? revision}){
    final next=DirectorySnapshot(categories,technicians,time,cached:cached,revision:revision);
    next._index=_index;
    return next;
  }
}
String cachedDate(BuildContext context,DateTime time){
  final local=time.toLocal();
  final format=MaterialLocalizations.of(context);
  return '${format.formatCompactDate(local)} • ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
class CachedDirectoryNotice extends StatelessWidget {
  final DirectorySnapshot? snapshot;
  const CachedDirectoryNotice({super.key,required this.snapshot});
  @override Widget build(BuildContext context){
    final data=snapshot;
    if(data==null||!data.cached||data.updatedAt==null)return const SizedBox.shrink();
    return Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(11),
      decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(13)),
      child:Row(children:[
        Icon(Icons.cloud_off_outlined,color:accentColor(context),size:22),
        const SizedBox(width:9),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('عرض آخر بيانات محفوظة',style:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w700)),
          Text('آخر تحديث: ${cachedDate(context,data.updatedAt!)}',
            style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
        ])),
      ]),
    );
  }
}

// Best-effort, privacy-minimized Dart diagnostics. No exception message,
// stack trace, customer input, device identifier, location or token is sent.
// Pending events survive a restart and are bounded; users can opt out.
class AppHealth {
  static const codes=<String>{
    'flutter_ui','dart_async','directory_timeout','directory_network',
    'directory_access','directory_response','report_send','cache_write','test'
  };
  static SharedPreferences? _prefs;
  static bool _enabled=true,_sending=false,_testing=false;
  static bool get enabled=>_enabled;
  static String get _queueKey=>'khidmatak.health.queue.v1.$apiUrl';
  static String get _enabledKey=>'khidmatak.health.enabled.v1';
  static final List<String> _queue=[];
  static final Map<String,DateTime> _last={};
  static DateTime? _retryAt,_lastTest;
  static void init(SharedPreferences prefs){
    _prefs=prefs;
    try{
      _enabled=prefs.getBool(_enabledKey)??true;
      if(_enabled){
        for(final entry in (prefs.getStringList(_queueKey)??const <String>[]).take(16)){
          if(_valid(entry)&&!_queue.contains(entry))_queue.add(entry);
        }
      }else{unawaited(_persist());}
    }catch(_){}
  }
  static bool _valid(String entry){
    final parts=entry.split('|');
    if(parts.length!=2)return false;
    final build=int.tryParse(parts[0]);
    return build!=null&&build>=802&&build<=100000&&codes.contains(parts[1])&&parts[1]!='test';
  }
  static Future<void> _persist() async{
    try{await _prefs?.setStringList(_queueKey,List<String>.of(_queue));}catch(_){}
  }
  static Future<bool> setEnabled(bool value) async{
    _enabled=value;
    if(!value){_queue.clear();_last.clear();await _persist();}
    try{
      final saved=await _prefs?.setBool(_enabledKey,value)??false;
      if(value){_retryAt=null;unawaited(flush());}
      return saved;
    }catch(_){return false;}
  }
  static void record(String code){
    if(!_enabled||!Directory.configured||!codes.contains(code)||code=='test')return;
    try{
      final now=DateTime.now();
      final previous=_last[code];
      if(previous!=null&&now.difference(previous)<const Duration(minutes:5))return;
      final entry='$appReleaseBuild|$code';
      if(_queue.length>=16||_queue.contains(entry))return;
      _last[code]=now;_queue.add(entry);
      unawaited(_persist());
      unawaited(flush());
    }catch(_){}
  }
  static String directoryCode(Object error){
    if(LocalDataCache.accessDenied(error))return 'directory_access';
    if(error is TimeoutException||error.toString().contains('TimeoutException'))return 'directory_timeout';
    final message=error.toString();
    if(message.contains('SocketException')||message.contains('ClientException')||
      message.contains('Failed host lookup')||message.contains('HandshakeException'))return 'directory_network';
    return 'directory_response';
  }
  static String message(String code)=>const <String,String>{
    'directory_access':'تعذر الوصول إلى بيانات الخدمة.',
    'directory_timeout':'استغرق الاتصال وقتاً أطول من المتوقع.',
    'directory_network':'الإنترنت أو الخادم غير متاح حالياً.',
    'directory_response':'تعذر تحميل بيانات الخدمة. حاول مرة أخرى.',
  }[code]??'تعذر إكمال العملية.';
  // null means delivery failed; false means the server declined the event.
  static Future<bool?> _send(int build,String code) async{
    if(!_enabled||!Directory.configured)return null;
    try{
      final response=await http.post(Directory.endpoint('rpc/khidmatak_record_health'),
        headers:Directory.headers,body:jsonEncode({'p_build':build,'p_event':code}))
        .timeout(const Duration(seconds:6));
      if(response.statusCode!=200)return null;
      final result=jsonDecode(response.body);
      return result is bool?result:null;
    }catch(_){return null;}
  }
  static Future<void> flush() async{
    if(!_enabled||_sending||_queue.isEmpty||!Directory.configured)return;
    if(_retryAt?.isAfter(DateTime.now())==true)return;
    _sending=true;
    try{
      for(int i=0;i<3&&_enabled&&_queue.isNotEmpty;i++){
        final entry=_queue.first;
        final parts=entry.split('|');
        final result=await _send(int.parse(parts[0]),parts[1]);
        if(result==null){
          // Optional migration or offline: fail silently, retry later.
          _retryAt=DateTime.now().add(const Duration(minutes:2));break;
        }
        // A server-side rate-limit decline is not retried.
        if(_queue.isNotEmpty&&_queue.first==entry){_queue.removeAt(0);await _persist();}
      }
    }catch(_){_retryAt=DateTime.now().add(const Duration(minutes:2));}
    finally{_sending=false;}
  }
  static Future<bool> sendTest() async{
    final now=DateTime.now();
    if(!_enabled||_testing||!Directory.configured||
      (_lastTest!=null&&now.difference(_lastTest!)<const Duration(seconds:10)))return false;
    _testing=true;_lastTest=now;
    try{return await _send(appReleaseBuild,'test')==true;}
    finally{_testing=false;}
  }
}

// Anonymous engagement statistics: only the action and published record ID.
// In-memory queue, bounded and best effort. Never delays call/WhatsApp,
// never retries an ambiguous write, and never collects a visitor identifier.
class AppAnalytics {
  static const _codes=<String>{'ad_view','ad_click','tech_view','phone_click','whatsapp_click','category_view'};
  static const _key='khidmatak.analytics.enabled.v1';
  static SharedPreferences? _prefs;
  static bool enabled=true;
  static bool _sending=false;
  static Timer? _timer;
  static DateTime? _retryAt;
  static final _pending=<String,Map<String,String>>{};
  static final _last=<String,DateTime>{};
  static void init(SharedPreferences prefs){
    _prefs=prefs;
    enabled=prefs.getBool(_key)??true;
  }
  static Future<bool> setEnabled(bool value) async {
    enabled=value;
    if(!value){_timer?.cancel();_timer=null;_pending.clear();_last.clear();}
    try{return await _prefs?.setBool(_key,value)??false;}catch(_){return false;}
  }
  static void record(String event,String id,{bool immediate=false}){
    if(!enabled||!Directory.configured||!_codes.contains(event)||id.isEmpty||
      id.length>128||id.startsWith('demo-'))return;
    final now=DateTime.now(),key='$event|$id';
    final cooldown=Duration(seconds:event=='ad_view'?60:event.endsWith('_click')?10:30);
    _last.removeWhere((_,time)=>now.difference(time)>const Duration(minutes:2));
    final last=_last[key];
    if(last!=null&&now.difference(last)<cooldown)return;
    if(_last.length>=512||_pending.length>=48||_retryAt?.isAfter(now)==true)return;
    _last[key]=now;
    _pending[key]={'event':event,'id':id};
    if(immediate||_pending.length>=16){unawaited(flush());}
    else{_schedule();}
  }
  static void _schedule(){
    if(!enabled||_timer!=null||_pending.isEmpty)return;
    _timer=Timer(const Duration(seconds:12),(){
      _timer=null;unawaited(flush());
    });
  }
  static Future<void> flush() async {
    if(!enabled||_sending||_pending.isEmpty||!Directory.configured)return;
    if(_retryAt?.isAfter(DateTime.now())==true){_pending.clear();return;}
    _timer?.cancel();_timer=null;
    _sending=true;
    final keys=_pending.keys.take(16).toList();
    final batch=[for(final key in keys)_pending.remove(key)!];
    try{
      final r=await http.post(Directory.endpoint('rpc/khidmatak_record_analytics'),
        headers:Directory.headers,body:jsonEncode({'p_events':batch}))
        .timeout(const Duration(seconds:6));
      if(r.statusCode!=200){
        _retryAt=DateTime.now().add(Duration(minutes:r.statusCode==404?15:2));
        _pending.clear();
      }
    }catch(_){
      // Dropping unsent data is intentional; a timeout may follow a commit.
      _retryAt=DateTime.now().add(const Duration(minutes:2));_pending.clear();
    }finally{
      _sending=false;_schedule();
    }
  }
}

// Small consistent touch targets, adaptive brand colors and clear groups.
class SettingsProgress extends StatelessWidget {
  const SettingsProgress({super.key});
  @override Widget build(BuildContext context)=>const SizedBox(
    width:19,height:19,child:CircularProgressIndicator(strokeWidth:2));
}
class SettingsHeading extends StatelessWidget {
  final String title;
  const SettingsHeading(this.title,{super.key});
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsetsDirectional.fromSTEB(3,0,3,7),
    child:Text(title,style:Theme.of(context).textTheme.bodySmall?.copyWith(
      color:accentColor(context),fontWeight:FontWeight.w700,fontSize:13)),
  );
}
class SettingsSection extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const SettingsSection({super.key,required this.title,required this.children});
  @override Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      SettingsHeading(title),
      Container(decoration:panelDecoration(context,radius:16),
        clipBehavior:Clip.antiAlias,child:Material(color:Colors.transparent,
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            for(var i=0;i<children.length;i++)...[
              if(i>0)Divider(height:1,indent:12,endIndent:12,color:borderColor(context)),
              children[i],
            ],
          ]))),
    ],
  );
}
class SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle,value;
  final Widget? trailing;
  final VoidCallback? onTap;
  const SettingsRow({super.key,required this.icon,required this.title,this.subtitle,
    this.value,this.trailing,this.onTap});
  @override Widget build(BuildContext context){
    final enabled=onTap!=null;
    final theme=Theme.of(context);
    return Semantics(button:true,enabled:enabled,child:InkWell(
      onTap:onTap,child:ConstrainedBox(constraints:const BoxConstraints(minHeight:52),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),child:Row(children:[
          Container(width:34,height:34,decoration:BoxDecoration(
            color:enabled?accentWash(context):theme.scaffoldBackgroundColor,
            borderRadius:BorderRadius.circular(10)),
            child:Icon(icon,color:enabled?accentColor(context):subtleText(context),size:20)),
          const SizedBox(width:10),
          Expanded(child:LayoutBuilder(builder:(context,box){
            final titleWidget=Text(title,style:theme.textTheme.bodyMedium?.copyWith(
              fontWeight:FontWeight.w700,color:enabled?theme.colorScheme.onSurface:subtleText(context)));
            final small=theme.textTheme.bodySmall?.copyWith(color:subtleText(context),fontSize:11.5);
            if(value!=null&&box.maxWidth>=180&&MediaQuery.textScalerOf(context).scale(12)<=17){
              return Row(children:[
                Expanded(child:titleWidget),const SizedBox(width:5),
                Flexible(child:Text(value!,style:small,textAlign:TextAlign.end,overflow:TextOverflow.ellipsis,maxLines:2)),
              ]);
            }
            return Column(mainAxisAlignment:MainAxisAlignment.center,
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                titleWidget,
                if(value!=null||subtitle!=null)...[
                  const SizedBox(height:2),Text(value??subtitle!,style:small),
                ],
              ]);
          })),
          const SizedBox(width:8),
          trailing??Icon(Icons.chevron_left_rounded,textDirection:TextDirection.ltr,size:20,color:subtleText(context)),
        ])),
      ),
    ));
  }
}
class SettingsAppearance extends StatelessWidget {
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;
  const SettingsAppearance({super.key,required this.mode,required this.onMode});
  Widget _choice(BuildContext context,ThemeMode option){
    final selected=mode==option;
    final fg=selected?Theme.of(context).colorScheme.onPrimary:accentColor(context);
    final icon={ThemeMode.system:Icons.smartphone_rounded,ThemeMode.light:Icons.light_mode_outlined,
      ThemeMode.dark:Icons.dark_mode_outlined}[option]!;
    final label={ThemeMode.system:'تلقائي',ThemeMode.light:'نهاري',ThemeMode.dark:'ليلي'}[option]!;
    return Semantics(selected:selected,button:true,child:Material(
      color:selected?accentColor(context):Theme.of(context).cardColor,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(11),
        side:BorderSide(color:selected?accentColor(context):borderColor(context))),
      clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>onMode(option),child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:4,vertical:9),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Icon(icon,size:22,color:fg),const SizedBox(height:4),
          Text(label,textAlign:TextAlign.center,style:TextStyle(
            fontSize:12,fontWeight:FontWeight.w700,color:selected?fg:Theme.of(context).colorScheme.onSurface)),
        ]),
      )),
    ));
  }
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.fromLTRB(12,10,12,11),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Icon(Icons.palette_outlined,color:accentColor(context),size:20),
          const SizedBox(width:8),
          Expanded(child:Text('المظهر',style:Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight:FontWeight.w700))),
        ]),
        const SizedBox(height:8),
        LayoutBuilder(builder:(context,box){
          if(box.maxWidth<225||MediaQuery.textScalerOf(context).scale(12)>19){
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              for(var i=0;i<ThemeMode.values.length;i++)...[
                if(i>0)const SizedBox(height:6),
                _choice(context,ThemeMode.values[i]),
              ],
            ]);
          }
          return Row(children:[
            for(var i=0;i<ThemeMode.values.length;i++)...[
              if(i>0)const SizedBox(width:6),
              Expanded(child:_choice(context,ThemeMode.values[i])),
            ],
          ]);
        }),
      ],
    ),
  );
}
class PrivacySettingsPage extends StatelessWidget {
  const PrivacySettingsPage({super.key});
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('الخصوصية والتشخيص')),
    body:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,18),children:[
      SettingsSection(title:'الخصوصية',children:[
        SettingsRow(icon:Icons.privacy_tip_outlined,title:'سياسة الخصوصية',
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const PolicyPage(privacy:true)))),
      ]),
      const SizedBox(height:14),
      const SettingsHeading('خيارات البيانات'),
      const HealthSettings(),
      const SizedBox(height:9),
      const AnalyticsSettings(),
    ]),
  );
}

class AnalyticsSettings extends StatefulWidget {
  const AnalyticsSettings({super.key});
  @override State<AnalyticsSettings> createState()=>_AnalyticsSettingsState();
}
class _AnalyticsSettingsState extends State<AnalyticsSettings>{
  bool saving=false;
  Future<void> change(bool value) async {
    setState(()=>saving=true);
    final ok=await AppAnalytics.setEnabled(value);
    if(!mounted)return;
    setState(()=>saving=false);
    if(!ok)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر حفظ خيار الإحصائيات.')));
  }
  @override Widget build(BuildContext context)=>Container(
    decoration:panelDecoration(context,radius:16),
    child:SwitchListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
      dense:true,
      secondary:Icon(Icons.bar_chart_rounded,color:accentColor(context)),
      title:const Text('إحصائيات الاستخدام'),
      subtitle:const Text('المساعدة في تحسين الخدمات عبر أعداد المشاهدات والنقرات دون معرّف للزبون.'),
      value:AppAnalytics.enabled,onChanged:saving?null:change),
  );
}

class HealthSettings extends StatefulWidget {
  const HealthSettings({super.key});
  @override State<HealthSettings> createState()=>_HealthSettingsState();
}
class _HealthSettingsState extends State<HealthSettings>{
  bool saving=false,testing=false;
  Future<void> change(bool value) async{
    setState(()=>saving=true);
    final ok=await AppHealth.setEnabled(value);
    if(!mounted)return;
    setState(()=>saving=false);
    if(!ok)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر حفظ إعداد التشخيص.')));
  }
  Future<void> test() async{
    setState(()=>testing=true);
    final ok=await AppHealth.sendTest();
    if(!mounted)return;
    setState(()=>testing=false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ok
      ?'وصل تقرير الاختبار. يمكنك مراجعته في لوحة الإدارة.'
      :'لم يؤكد الخادم استلام الاختبار. تحقق من الاتصال وملف SQL ثم حاول لاحقاً.')));
  }
  @override Widget build(BuildContext context)=>Container(
    decoration:panelDecoration(context,radius:16),child:Column(children:[
      SwitchListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
        dense:true,
        secondary:Icon(Icons.health_and_safety_outlined,color:accentColor(context)),
        title:const Text('تشخيص التطبيق'),
        subtitle:const Text('إرسال رموز الأخطاء التقنية فقط للمساعدة في إصلاحها.'),
        value:AppHealth.enabled,onChanged:saving||testing?null:change),
      const Divider(height:1,indent:15,endIndent:15),
      ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
        leading:Icon(Icons.bug_report_outlined,color:accentColor(context)),
        title:const Text('إرسال تقرير اختبار'),
        subtitle:const Text('اختبار الاتصال بنظام رصد الأعطال دون إيقاف التطبيق'),
        enabled:AppHealth.enabled&&!testing&&!saving&&Directory.configured,
        trailing:testing?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):
          const Icon(Icons.chevron_left_rounded,textDirection:TextDirection.ltr),
        onTap:AppHealth.enabled&&!testing&&!saving&&Directory.configured?test:null),
    ]),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license=await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Tajawal'],license);
  });
  final prefs = await SharedPreferences.getInstance();
  // Also opt in explicitly on Android builds that do not enable edge-to-edge
  // automatically. A device/platform failure must not block opening the app.
  if(!kIsWeb&&defaultTargetPlatform==TargetPlatform.android){
    try{
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      _androidEdgeToEdge=true;
    }catch(_){}
  }
  final storedMode=prefs.getString('mode');
  final initialBrightness=storedMode==ThemeMode.dark.name?Brightness.dark:
    storedMode==ThemeMode.light.name?Brightness.light:PlatformDispatcher.instance.platformBrightness;
  SystemChrome.setSystemUIOverlayStyle(themedSystemBars(initialBrightness,
    initialBrightness==Brightness.dark?night:paper));
  AppHealth.init(prefs);
  AppAnalytics.init(prefs);
  FlutterError.onError=(details){
    if(!kReleaseMode)FlutterError.presentError(details);
    AppHealth.record('flutter_ui');
  };
  PlatformDispatcher.instance.onError=(error,stack){
    AppHealth.record('dart_async');
    // Preserve normal debugger error reporting in development builds.
    return kReleaseMode;
  };
  if(kReleaseMode){
    ErrorWidget.builder=(_)=>const Directionality(
      textDirection:TextDirection.rtl,child:ColoredBox(color:paper,
        child:Center(child:Text('حدث خطأ. حاول العودة والتحديث.',
          maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
          style:TextStyle(color:ink,fontSize:13)))));
  }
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
  bool _showSplash = true;
  late final Timer _splashTimer;
  late final ThemeData _lightTheme=theme(Brightness.light);
  late final ThemeData _darkTheme=theme(Brightness.dark);
  @override void initState() {
    super.initState();
    mode = ThemeMode.values.firstWhere((m)=>m.name==widget.prefs.getString('mode'), orElse:()=>ThemeMode.system);
    onboarded = widget.prefs.getBool('onboarded') ?? false;
    // Load the directory behind the startup artwork; don't delay network requests.
    _splashTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _showSplash = false);
    });
  }
  @override void dispose() {
    _splashTimer.cancel();
    super.dispose();
  }
  void setMode(ThemeMode m) { setState(()=>mode=m); widget.prefs.setString('mode',m.name); }
  ThemeData theme(Brightness b) {
    final dark=b==Brightness.dark;
    final primary=dark?gold:mutedGold;
    final background=dark?night:paper;
    final surface=dark?darkSurface:Colors.white;
    final outline=dark?const Color(0xFF343A37):const Color(0xFFE8E5DB);
    final scheme=ColorScheme.fromSeed(seedColor:gold,brightness:b).copyWith(
      primary:primary, onPrimary:dark?ink:Colors.white,
      surface:surface, onSurface:dark?const Color(0xFFF5F4EF):ink,
      outline: outline, outlineVariant:outline,
    );
    final base=ThemeData(useMaterial3:true,brightness:b,colorScheme:scheme,fontFamily:appFont,
      splashFactory:InkRipple.splashFactory,highlightColor:primary.withOpacity(.06),
      splashColor:primary.withOpacity(.13));
    return base.copyWith(
      scaffoldBackgroundColor:background, cardColor:surface,
      textTheme:base.textTheme.copyWith(
        headlineSmall:base.textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800,fontSize:23,height:1.35),
        titleLarge:base.textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800,fontSize:DirectoryUi.heading,height:1.35),
        titleMedium:base.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w700,fontSize:DirectoryUi.title,height:1.4),
        bodyLarge:base.textTheme.bodyLarge?.copyWith(fontSize:DirectoryUi.title,height:1.45),
        bodyMedium:base.textTheme.bodyMedium?.copyWith(fontSize:DirectoryUi.body,height:1.55),
        bodySmall:base.textTheme.bodySmall?.copyWith(fontSize:DirectoryUi.small,height:1.45),
        labelLarge:base.textTheme.labelLarge?.copyWith(fontSize:DirectoryUi.body,fontWeight:FontWeight.w700),
        labelMedium:base.textTheme.labelMedium?.copyWith(fontSize:DirectoryUi.small),
      ),
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
        backgroundColor:dark?gold:mutedGold, foregroundColor:dark?ink:Colors.white,
        disabledBackgroundColor:dark?const Color(0xFF303633):const Color(0xFFECECE7),
        disabledForegroundColor:dark?const Color(0xFF9CA39F):const Color(0xFF777B76),
        padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),
        minimumSize:const Size(0,DirectoryUi.controlHeight),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),
        textStyle:const TextStyle(fontWeight:FontWeight.w700),
      )),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
        foregroundColor:dark?gold:mutedGold, side:BorderSide(color:outline),
        minimumSize:const Size(0,DirectoryUi.controlHeight),padding:const EdgeInsets.symmetric(horizontal:12,vertical:11),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),
        textStyle:const TextStyle(fontWeight:FontWeight.w700),
      )),
      appBarTheme:AppBarTheme(backgroundColor:background,foregroundColor:scheme.onSurface,
        surfaceTintColor:Colors.transparent,centerTitle:true,elevation:0,toolbarHeight:56,
        titleTextStyle:TextStyle(color:scheme.onSurface,fontFamily:appFont,fontSize:19,fontWeight:FontWeight.w800),
        systemOverlayStyle:themedSystemBars(b,background)),
      inputDecorationTheme:InputDecorationTheme(
        filled:true, fillColor:surface, isDense:true,
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(15),borderSide:BorderSide(color:outline)),
        enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(15),borderSide:BorderSide(color:outline)),
        focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(15),borderSide:BorderSide(color:primary,width:1.4)),
        contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:15),
      ),
      iconTheme:base.iconTheme.copyWith(size:DirectoryUi.icon),
      dividerColor:outline,
    );
  }
  @override Widget build(BuildContext context) => MaterialApp(
    title:'KHIDMATAK', debugShowCheckedModeBanner:false, locale:const Locale('ar'),
    supportedLocales:const [Locale('ar'),Locale('en')],
    localizationsDelegates:GlobalMaterialLocalizations.delegates,
    theme:_lightTheme, darkTheme:_darkTheme, themeMode:mode,
    builder:(ctx,child){
      final reduceMotion=MediaQuery.of(ctx).disableAnimations;
      final theme=Theme.of(ctx);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value:themedSystemBars(theme.brightness,theme.scaffoldBackgroundColor),
        child:ColoredBox(color:theme.scaffoldBackgroundColor,
          child:Stack(fit:StackFit.expand,children:[
        AbsorbPointer(absorbing:_showSplash,
          child:ExcludeSemantics(excluding:_showSplash,
            // Consume bottom/side system insets once for every Android route.
            // App bars and onboarding already handle the top status inset.
            child:_androidEdgeToEdge?SafeArea(top:false,child:child??const SizedBox.expand())
              :child??const SizedBox.expand())),
        Positioned.fill(child:IgnorePointer(ignoring:!_showSplash,
          child:AnimatedSwitcher(
            duration:reduceMotion?Duration.zero:const Duration(milliseconds:180),
            child:_showSplash?const BrandSplash(key:ValueKey('brand-splash'))
                :const SizedBox.expand(key:ValueKey('brand-ready')),
          ),
        )),
      ])));
    },
    home:onboarded?Home(prefs:widget.prefs,mode:mode,onMode:setMode)
      :Onboarding(onDone:(){widget.prefs.setBool('onboarded',true);setState(()=>onboarded=true);}),
  );
}

// Onboarding: the approved staggered gold Bento artwork, without a skip action.
class Onboarding extends StatefulWidget {
  final VoidCallback onDone;
  const Onboarding({super.key,required this.onDone});
  @override State<Onboarding> createState()=>_OnboardingState();
}
class _OnboardingState extends State<Onboarding> {
  final controller=PageController();
  int page=0;
  static const items=[
    ('كل خدماتك في مكان واحد','اختر الخدمة التي تحتاجها.'),
    ('اختر الفني المناسب','اعثر على الفني حسب التخصص ومنطقة عمله في شمال البصرة.'),
    ('تواصل مباشرة','اتصل بالفني أو تواصل معه عبر واتساب.'),
  ];
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final dark=isNight(context);
    final reduceMotion=MediaQuery.of(context).disableAnimations;
    final canvasColor=dark?const Color(0xFF101715):paper;
    final inkColor=dark?const Color(0xFFF5F4F0):ink;
    final primary=accentColor(context);
    return Scaffold(
      backgroundColor:canvasColor,
      body:AnnotatedRegion<SystemUiOverlayStyle>(
        value:themedSystemBars(Theme.of(context).brightness,canvasColor),
        child:DecoratedBox(
          decoration:BoxDecoration(gradient:RadialGradient(
            center:const Alignment(0,-.17),radius:1.04,
            colors:dark?const [Color(0xFF212B26),Color(0xFF101715)]
              :const [Color(0xFFFFFFFF),Color(0xFFF2EFE6)])),
          child:SafeArea(child:LayoutBuilder(builder:(context,outer){
            final compact=outer.maxHeight<560;
            final padding=outer.maxWidth<330?16.0:24.0;
            return Padding(padding:EdgeInsets.fromLTRB(padding,compact?9:24,padding,compact?12:22),
              child:Column(children:[
                const Brand(),
                SizedBox(height:compact?4:14),
                Expanded(child:PageView.builder(
                  controller:controller,itemCount:items.length,
                  onPageChanged:(v)=>setState(()=>page=v),
                  itemBuilder:(context,i)=>LayoutBuilder(builder:(context,box){
                    final artworkWidth=(box.maxHeight*.66).clamp(168.0,348.0)
                      .toDouble().clamp(0.0,box.maxWidth).toDouble();
                    return SingleChildScrollView(
                      padding:const EdgeInsets.symmetric(vertical:10),
                      child:ConstrainedBox(constraints:BoxConstraints(minHeight:(box.maxHeight-20).clamp(0.0,double.infinity).toDouble()),
                        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                          Center(child:SizedBox(width:artworkWidth,
                            child:AspectRatio(aspectRatio:1.08,
                              child:OnboardingBentoArtwork(step:i,active:page==i)))),
                          SizedBox(height:compact?18:30),
                          Text(items[i].$1,textAlign:TextAlign.center,
                            style:TextStyle(color:inkColor,fontWeight:FontWeight.w800,
                              fontSize:compact?23:27,height:1.35)),
                          const SizedBox(height:11),
                          Container(width:42,height:3,decoration:BoxDecoration(
                            color:primary,borderRadius:BorderRadius.circular(9))),
                          const SizedBox(height:12),
                          ConstrainedBox(constraints:const BoxConstraints(maxWidth:355),
                            child:Text(items[i].$2,textAlign:TextAlign.center,
                              style:TextStyle(color:subtleText(context),fontSize:15,height:1.55))),
                        ]),
                      ),
                    );
                  }),
                )),
                SizedBox(height:compact?7:14),
                Semantics(label:'صفحة ${page+1} من ${items.length}',
                  child:ExcludeSemantics(child:Row(mainAxisAlignment:MainAxisAlignment.center,
                    children:List.generate(items.length,(i)=>AnimatedContainer(
                      duration:reduceMotion?Duration.zero:const Duration(milliseconds:220),
                      width:page==i?26:8,height:8,margin:const EdgeInsets.symmetric(horizontal:4),
                      decoration:BoxDecoration(color:page==i?primary:subtleText(context).withOpacity(.45),
                        borderRadius:BorderRadius.circular(20))))))),
                SizedBox(height:compact?12:22),
                SizedBox(width:double.infinity,child:FilledButton(
                  style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:ink,
                    minimumSize:Size(0,compact?48:54),padding:const EdgeInsets.symmetric(vertical:14,horizontal:16),
                    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),
                    textStyle:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
                  onPressed:page==items.length-1?widget.onDone:(){
                    if(!controller.hasClients)return;
                    if(reduceMotion){controller.jumpToPage(page+1);}
                    else{controller.nextPage(duration:const Duration(milliseconds:300),curve:Curves.easeOutCubic);}
                  },
                  child:Text(page==items.length-1?'ابدأ الآن':'التالي',textAlign:TextAlign.center),
                )),
              ]),
            );
          })),
        ),
      ),
    );
  }
}

// A native Flutter geometric illustration, so the five elegant cards scale
// without images, a network connection, or a new dependency. Each step has
// meaningful icons and a short one-time staggered movement.
class OnboardingBentoArtwork extends StatelessWidget {
  final int step;
  final bool active;
  const OnboardingBentoArtwork({super.key,required this.step,required this.active});
  static const layouts=<List<IconData>>[
    [Icons.ac_unit_rounded,Icons.electric_bolt_rounded,Icons.handyman_rounded,
      Icons.construction_rounded,Icons.home_repair_service_rounded],
    [Icons.location_on_outlined,Icons.search_rounded,Icons.person_outline_rounded,
      Icons.grid_view_rounded,Icons.favorite_border_rounded],
    [Icons.call_rounded,Icons.chat_outlined,Icons.phone_in_talk_rounded,
      Icons.person_outline_rounded,Icons.share_outlined],
  ];
  // x, y, width, height are fractions of the illustration area.
  static const slots=<List<double>>[
    [.14,.055,.365,.285],
    [.552,.145,.365,.285],
    [.065,.375,.455,.338],
    [.553,.468,.378,.285],
    [.325,.778,.435,.195],
  ];
  @override Widget build(BuildContext context){
    final dark=isNight(context);
    final reduceMotion=MediaQuery.of(context).disableAnimations;
    return ExcludeSemantics(child:LayoutBuilder(builder:(context,box){
      final w=box.maxWidth,h=box.maxHeight;
      return Stack(clipBehavior:Clip.none,children:[
        Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(
          gradient:RadialGradient(radius:.78,colors:[
            gold.withOpacity(dark ? .14 : .24),gold.withOpacity(0),
          ])))),
        for(int i=0;i<slots.length;i++)
          Positioned(left:w*slots[i][0],top:h*slots[i][1],
            width:w*slots[i][2],height:h*slots[i][3],
            child:TweenAnimationBuilder<double>(
              key:ValueKey('bento-$step-$i-$active-$reduceMotion'),
              tween:Tween<double>(begin:active&&!reduceMotion?0.0:1.0,end:1.0),
              duration:active&&!reduceMotion?Duration(milliseconds:360+i*65):Duration.zero,
              curve:Curves.easeOutCubic,
              builder:(context,t,child)=>Opacity(opacity:.25+.75*t,
                child:Transform.translate(offset:Offset(0,9*(1-t)),
                  child:Transform.scale(scale:.92+.08*t,child:child))),
              child:_OnboardingBentoTile(icon:layouts[step][i],highlight:i==0||i==2||i==3),
            )),
      ]);
    }));
  }
}
class _OnboardingBentoTile extends StatelessWidget {
  final IconData icon;
  final bool highlight;
  const _OnboardingBentoTile({required this.icon,required this.highlight});
  @override Widget build(BuildContext context){
    final dark=isNight(context);
    return LayoutBuilder(builder:(context,box){
      final side=box.biggest.shortestSide;
      final bright=dark?gold:mutedGold;
      return DecoratedBox(
        decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(side*.21),
          gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
            colors:dark?[
              highlight?const Color(0xFF3B3C2D):const Color(0xFF282F2B),
              const Color(0xFF131C18),
            ]:[
              highlight?const Color(0xFFFFF8E7):Colors.white,
              const Color(0xFFF0EDE3),
            ]),
          border:Border.all(color:highlight?bright.withOpacity(dark ? .78 : .48):borderColor(context),width:1.1),
          boxShadow:[
            BoxShadow(color:Colors.black.withOpacity(dark ? .20 : .07),blurRadius:13,offset:const Offset(0,5)),
            if(highlight)BoxShadow(color:gold.withOpacity(dark ? .18 : .15),blurRadius:12,spreadRadius:.2),
          ]),
        child:Center(child:Icon(icon,color:bright,size:side*.56)),
      );
    });
  }
}
// Brand identity: home roof, the letter K, and an integrated wrench.
// The approved mark is redrawn as a scalable Flutter path so no image assets,
// new packages, or pubspec edits are needed for the app's header and splash.
const brandCharcoal = Color(0xFF131918);
const brandGold = Color(0xFFD4B77D);

class BrandMarkPainter extends CustomPainter {
  const BrandMarkPainter();
  @override void paint(Canvas canvas, Size size) {
    final side=size.shortestSide;
    canvas.save();
    canvas.translate((size.width-side)/2,(size.height-side)/2);
    canvas.scale(side/1254,side/1254);
    final mark=Path()
      ..moveTo(252,547)
      ..lineTo(627,270)
      ..lineTo(793,393)
      ..lineTo(793,335)
      ..lineTo(889,335)
      ..lineTo(889,464)
      ..lineTo(1001,547)
      ..lineTo(1001,645)
      ..lineTo(937,604)
      ..lineTo(937,974)
      ..lineTo(877,974)
      ..lineTo(877,563)
      ..lineTo(627,378)
      ..lineTo(378,563)
      ..lineTo(378,921)
      ..lineTo(408,921)
      ..lineTo(408,572)
      ..lineTo(527,483)
      ..lineTo(527,672)
      ..lineTo(726,484)
      ..lineTo(807,544)
      ..lineTo(624,718)
      ..lineTo(707,793)
      ..cubicTo(770,763,830,794,850,854)
      ..lineTo(772,845)
      ..lineTo(740,882)
      ..lineTo(766,923)
      ..lineTo(842,930)
      ..cubicTo(807,992,727,995,682,951)
      ..cubicTo(669,939,660,925,656,909)
      ..lineTo(528,783)
      ..lineTo(528,973)
      ..lineTo(318,973)
      ..lineTo(318,605)
      ..lineTo(252,645)
      ..close();
    final paint=Paint()
      ..color=brandGold
      ..isAntiAlias=true;
    canvas.drawPath(mark,paint);
    canvas.restore();
  }
  @override bool shouldRepaint(covariant BrandMarkPainter oldDelegate)=>false;
}

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key,this.size=39});
  @override Widget build(BuildContext context)=>SizedBox.square(
    dimension:size,
    child:DecoratedBox(
      decoration:BoxDecoration(
        color:brandCharcoal,
        borderRadius:BorderRadius.circular(size*.28),
        border:Border.all(color:brandGold.withOpacity(.34)),
      ),
      child:const CustomPaint(painter:BrandMarkPainter()),
    ),
  );
}

class BrandWordmark extends StatelessWidget {
  final double fontSize;
  const BrandWordmark({super.key,this.fontSize=20});
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.ltr,
    child:Text.rich(TextSpan(style:TextStyle(
      color:Theme.of(context).colorScheme.onSurface,
      fontFamily:'Roboto',fontSize:fontSize,fontWeight:FontWeight.w900,letterSpacing:.4,
    ),children:[
      const TextSpan(text:'KHIDMA'),
      TextSpan(text:'TAK',style:TextStyle(color:accentColor(context))),
    ]),maxLines:1,overflow:TextOverflow.ellipsis),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.ltr,
    child:Row(mainAxisSize:MainAxisSize.min,children:const [
      BrandMark(),
      SizedBox(width:9),
      Flexible(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:BrandWordmark())),
    ]),
  );
}

class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key});
  @override Widget build(BuildContext context){
    final reduceMotion=MediaQuery.of(context).disableAnimations;
    final background=Theme.of(context).scaffoldBackgroundColor;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:themedSystemBars(Theme.of(context).brightness,background),
      child:ColoredBox(color:background,child:SafeArea(child:Center(
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:32),
          child:TweenAnimationBuilder<double>(
            tween:Tween(begin:0.0,end:1.0),
            duration:reduceMotion?Duration.zero:const Duration(milliseconds:480),
            curve:Curves.easeOutCubic,
            builder:(context,value,child)=>Opacity(
              opacity:value,
              child:Transform.scale(scale:.88+.12*value,child:child),
            ),
            child:FittedBox(fit:BoxFit.scaleDown,
              child:Column(mainAxisSize:MainAxisSize.min,children:const [
                BrandMark(size:134),
                SizedBox(height:24),
                BrandWordmark(fontSize:32),
              ]),
            ),
          ),
        ),
      ))),
    );
  }
}
class ServiceMark extends StatelessWidget {
  final String code;
  final double size;
  const ServiceMark({super.key,required this.code,this.size=49});
  @override Widget build(BuildContext context){
    final color=serviceColor(context,code);
    return Container(width:size,height:size,decoration:BoxDecoration(
      color:color.withOpacity(Theme.of(context).brightness == Brightness.dark ? .16 : .095),
      borderRadius:BorderRadius.circular(size*.29)),
      child:Icon(iconMap[code]??Icons.home_repair_service_outlined,color:color,size:size*.54));
  }
}
class SectionLabel extends StatelessWidget{
  final String text;
  final Widget? trailing;
  const SectionLabel(this.text,{super.key,this.trailing});
  @override Widget build(BuildContext context)=>Row(children:[
    Expanded(child:Text(text,style:Theme.of(context).textTheme.titleLarge)),
    if(trailing!=null)trailing!,
  ]);
}
class TextPanel extends StatelessWidget{
  final String title,text;
  final IconData icon;
  const TextPanel({super.key,required this.title,required this.text,required this.icon});
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(17),decoration:panelDecoration(context),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Icon(icon,color:Theme.of(context).colorScheme.primary,size:21),const SizedBox(width:9),
        Expanded(child:Text(title,style:Theme.of(context).textTheme.titleMedium))]),
      const SizedBox(height:9),Text(text,style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:subtleText(context))),
    ]),
  );
}

// Keep only the rotating full-width header. Side placements stay in the
// database for existing versions and can be reassigned in administration.
class AdBento extends StatelessWidget {
  final List<BannerAd> ads;
  final bool enabled,cached;
  final DateTime? refreshedAt;
  const AdBento({super.key,required this.ads,required this.enabled,
    this.cached=false,this.refreshedAt});
  @override Widget build(BuildContext context){
    final slides=ads.where((ad)=>ad.placement=='slider').take(adLimitPerPlacement).toList();
    if(slides.isEmpty)return const SizedBox.shrink();
    return LayoutBuilder(builder:(context,constraints){
      final w=constraints.maxWidth;
      final decodeWidth=mediaDecodeWidth(context,w,min:192,max:1000);
      // Reset verification only if the artwork set or decode size changes;
      // routine parent rebuilds keep already verified images and their cache.
      final signature=jsonEncode([decodeWidth,
        for(final ad in slides)[ad.id,ad.imageUrl,ad.imageOnly]]);
      return _ReadyAdStrip(key:ValueKey(signature),ads:slides,enabled:enabled,
        cached:cached,refreshedAt:refreshedAt,decodeWidth:decodeWidth,
        artworkHeight:(w/adWideRatio).clamp(100.0,180.0).toDouble());
    });
  }
}

// Never reserve a banner or display its footer for pending or broken images.
// A text-only promotion is still allowed when deliberately created without an
// image; an invalid URL, failed image or missing image-only artwork is not.
class _ReadyAdStrip extends StatefulWidget {
  final List<BannerAd> ads;
  final bool enabled,cached;
  final DateTime? refreshedAt;
  final int decodeWidth;
  final double artworkHeight;
  const _ReadyAdStrip({super.key,required this.ads,required this.enabled,
    required this.cached,required this.refreshedAt,required this.decodeWidth,
    required this.artworkHeight});
  @override State<_ReadyAdStrip> createState()=>_ReadyAdStripState();
}
class _ReadyAdStripState extends State<_ReadyAdStrip> {
  final Map<String,ImageProvider<Object>> _readyImages={};
  final Set<VoidCallback> _cancelProbes={};
  int _generation=0;
  bool _loading=false;
  bool _textOnly(BannerAd ad)=>!ad.imageOnly&&(ad.imageUrl??'').trim().isEmpty&&
    (ad.title.trim().isNotEmpty||ad.subtitle.trim().isNotEmpty);
  @override void initState(){super.initState();_schedule();}
  @override void didUpdateWidget(covariant _ReadyAdStrip oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!widget.enabled&&oldWidget.enabled)_cancel();
    if(widget.enabled&&(!oldWidget.enabled||widget.refreshedAt!=oldWidget.refreshedAt))_schedule();
  }
  void _schedule(){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&widget.enabled)unawaited(_loadMissing());
    });
  }
  void _cancel(){
    _generation++;
    _loading=false;
    for(final cancel in List<VoidCallback>.of(_cancelProbes))cancel();
    _cancelProbes.clear();
  }
  @override void dispose(){_cancel();super.dispose();}
  Future<bool> _probe(ImageProvider<Object> provider,ImageConfiguration configuration){
    final stream=provider.resolve(configuration);
    final done=Completer<bool>();
    late final ImageStreamListener listener;
    late final VoidCallback cancel;
    Timer? timeout;
    void finish(bool ready){
      if(done.isCompleted)return;
      done.complete(ready);
      timeout?.cancel();
      stream.removeListener(listener);
      _cancelProbes.remove(cancel);
    }
    cancel=()=>finish(false);
    listener=ImageStreamListener((info,_){
      // The decoded result is retained in Flutter's bounded image cache.
      info.dispose();
      finish(true);
    },onError:(Object error,StackTrace? stackTrace)=>finish(false));
    _cancelProbes.add(cancel);
    timeout=Timer(const Duration(seconds:10),cancel);
    try{stream.addListener(listener);}catch(_){finish(false);}
    return done.future;
  }
  Future<void> _loadMissing() async{
    if(_loading||!widget.enabled||!mounted)return;
    _loading=true;
    final generation=_generation;
    final configuration=createLocalImageConfiguration(context);
    final pending=widget.ads.where((ad)=>ad.image!=null&&!_readyImages.containsKey(ad.id)).toList();
    var next=0;
    // At most two artwork probes run at once. The service directory remains
    // interactive and the first verified banner can appear immediately.
    Future<void> worker() async{
      while(mounted&&widget.enabled&&generation==_generation&&next<pending.length){
        final ad=pending[next++];
        try{
          final provider=ResizeImage.resizeIfNeeded(widget.decodeWidth,null,
            CachedNetworkImageProvider(ad.image!.toString()));
          final ready=await _probe(provider,configuration);
          if(!mounted||generation!=_generation||!widget.enabled)return;
          if(ready)setState(()=>_readyImages[ad.id]=provider);
        }catch(_){
          // This artwork stays hidden. A later successful metadata refresh
          // or returning to Home will give missing images another chance.
        }
      }
    }
    try{await Future.wait([worker(),worker()]);}
    finally{if(generation==_generation)_loading=false;}
  }
  void _artworkFailed(String id,ImageProvider<Object> provider){
    // If an evicted image later fails to resolve, remove it from rotation.
    // Avoid setState from inside Image.errorBuilder's build phase.
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&identical(_readyImages[id],provider))setState(()=>_readyImages.remove(id));
    });
  }
  @override Widget build(BuildContext context){
    final slides=widget.ads.where((ad)=>_readyImages.containsKey(ad.id)||_textOnly(ad)).toList();
    if(slides.isEmpty)return const SizedBox.shrink();
    return Column(mainAxisSize:MainAxisSize.min,children:[
      if(widget.cached)Padding(padding:const EdgeInsets.only(bottom:4),
        child:Align(alignment:AlignmentDirectional.centerStart,
          child:Text('إعلانات محفوظة',style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))))),
      SizedBox(width:double.infinity,height:widget.artworkHeight+adFooterHeight,child:AdCarousel(
        key:ValueKey('slider:${slides.map((ad)=>ad.id).join(',')}'),
        ads:slides,enabled:widget.enabled,placement:'slider',
        readyImages:Map<String,ImageProvider<Object>>.of(_readyImages),onArtworkFailed:_artworkFailed)),
      const SizedBox(height:8),
    ]);
  }
}
class AdCarousel extends StatefulWidget {
  final List<BannerAd> ads;
  final bool enabled;
  final String placement;
  final Map<String,ImageProvider<Object>> readyImages;
  final void Function(String,ImageProvider<Object>) onArtworkFailed;
  const AdCarousel({super.key,required this.ads,required this.enabled,this.placement='slider',
    required this.readyImages,required this.onArtworkFailed});
  bool get main=>placement=='slider';
  bool get golden=>placement=='top';
  Duration get interval=>Duration(seconds:placement=='top'?6:placement=='bottom'?7:5);
  @override State<AdCarousel> createState()=>_AdCarouselState();
}
class _AdCarouselState extends State<AdCarousel> with WidgetsBindingObserver {
  late final PageController controller;
  Timer? timer, impressionTimer;
  final _artworkKey=GlobalKey();
  String? _visibleAd;
  DateTime? _visibleSince;
  bool _counted=false;
  int current=0;
  bool touching=false;
  bool userPaused=false;
  bool resumed=true;
  bool reducedMotion=false;
  @override void initState(){
    super.initState();
    controller=PageController(initialPage:widget.ads.length>1?widget.ads.length*1000:0,keepPage:false);
    WidgetsBinding.instance.addObserver(this);
    resumed=WidgetsBinding.instance.lifecycleState==null||
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    // The timer does not fetch anything. It samples only the currently
    // displayed banner, including single ads and paused carousels.
    impressionTimer=Timer.periodic(const Duration(milliseconds:500),(_)=>sampleImpression());
  }
  void resetImpression(){_visibleAd=null;_visibleSince=null;_counted=false;}
  void sampleImpression(){
    if(!mounted||!widget.enabled||!resumed||!AppAnalytics.enabled||
      widget.ads.isEmpty||ModalRoute.of(context)?.isCurrent!=true||
      (controller.hasClients&&controller.position.isScrollingNotifier.value)){
      resetImpression();return;
    }
    final render=_artworkKey.currentContext?.findRenderObject();
    if(render is! RenderBox||!render.attached||!render.hasSize){resetImpression();return;}
    final viewportCandidate=RenderAbstractViewport.maybeOf(render);
    if(viewportCandidate is! RenderBox){resetImpression();return;}
    // RenderAbstractViewport and RenderBox are independent interfaces.
    // After the checked cast, use only the RenderBox API for geometry.
    final viewport=viewportCandidate as RenderBox;
    if(!viewport.attached||!viewport.hasSize){resetImpression();return;}
    final bounds=render.localToGlobal(Offset.zero)&render.size;
    final viewportBounds=viewport.localToGlobal(Offset.zero)&viewport.size;
    final screen=Offset.zero&MediaQuery.sizeOf(context);
    final intersection=bounds.intersect(viewportBounds).intersect(screen);
    if(bounds.isEmpty||intersection.isEmpty||!bounds.isFinite||!intersection.isFinite||
      intersection.width*intersection.height<bounds.width*bounds.height*.5){
      resetImpression();return;
    }
    final ad=widget.ads[current%widget.ads.length];
    final now=DateTime.now();
    if(_visibleAd!=ad.id){_visibleAd=ad.id;_visibleSince=now;_counted=false;return;}
    if(!_counted&&_visibleSince!=null&&now.difference(_visibleSince!)>=const Duration(seconds:1)){
      _counted=true;AppAnalytics.record('ad_view',ad.id);
    }
  }
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    reducedMotion=MediaQuery.of(context).disableAnimations;
    restart();
  }
  @override void didUpdateWidget(covariant AdCarousel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.enabled!=widget.enabled||oldWidget.interval!=widget.interval)restart();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    resumed=state==AppLifecycleState.resumed;resetImpression();restart();
  }
  void restart(){
    timer?.cancel();timer=null;
    if(!widget.enabled||!resumed||touching||userPaused||reducedMotion||widget.ads.length<2)return;
    timer=Timer.periodic(widget.interval,(_){
      if(!mounted||!controller.hasClients||controller.position.isScrollingNotifier.value)return;
      final page=controller.page?.round()??controller.initialPage;
      controller.animateToPage(page+1,duration:const Duration(milliseconds:500),curve:Curves.easeInOutCubic);
    });
  }
  void togglePause(){setState(()=>userPaused=!userPaused);restart();}
  @override void dispose(){timer?.cancel();impressionTimer?.cancel();controller.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  // All disclosure, navigation indicators, and pause controls live in
  // a separate footer below the artwork, never on top of the ad image.
  Widget footer(BuildContext context,bool many){
    final ad=widget.ads[current%widget.ads.length];
    final counter=Text('${current+1}/${widget.ads.length}',textDirection:TextDirection.ltr,
      style:TextStyle(color:subtleText(context),fontSize:10.5,fontWeight:FontWeight.w700));
    final dots=Row(mainAxisSize:MainAxisSize.min,children:[
      for(var i=0;i<widget.ads.length;i++)
        Padding(padding:const EdgeInsets.symmetric(horizontal:1.75),
          child:AnimatedContainer(duration:reducedMotion?Duration.zero:const Duration(milliseconds:180),
            width:i==current?12:5,height:5,
            decoration:BoxDecoration(
              color:i==current?accentColor(context):subtleText(context).withOpacity(.45),
              borderRadius:BorderRadius.circular(8)))),
    ]);
    return SizedBox(height:adFooterHeight,child:Padding(
      padding:const EdgeInsets.only(top:3,left:3,right:3),
      child:Row(children:[
        Expanded(child:Align(alignment:AlignmentDirectional.centerStart,
          child:FittedBox(fit:BoxFit.scaleDown,alignment:AlignmentDirectional.centerStart,child:Row(
            mainAxisSize:MainAxisSize.min,children:[
              Text('إعلان',style:TextStyle(color:subtleText(context),fontSize:10,fontWeight:FontWeight.w600)),
              if(ad.target!=null)...[
                const SizedBox(width:4),
                Icon(Icons.open_in_new_rounded,size:12,color:subtleText(context)),
              ],
            ])))),
        if(many)Expanded(flex:widget.main?3:2,child:Semantics(
          label:'الإعلان ${current+1} من ${widget.ads.length}',
          child:Center(child:FittedBox(fit:BoxFit.scaleDown,child:widget.main?dots:counter)))),
        if(many&&!reducedMotion)IconButton(
          tooltip:userPaused?'تشغيل الإعلانات':'إيقاف حركة الإعلانات',
          visualDensity:VisualDensity.compact,
          padding:EdgeInsets.zero,
          constraints:const BoxConstraints.tightFor(width:30,height:25),
          icon:Icon(userPaused?Icons.play_arrow_rounded:Icons.pause_rounded,
            color:accentColor(context),size:18),
          onPressed:togglePause,
        )else if(many)const SizedBox(width:26),
      ]),
    ));
  }
  Widget tile(BannerAd ad)=>AdTile(ad:ad,golden:widget.golden,isSlider:widget.main,
    artwork:widget.readyImages[ad.id],onArtworkFailed:widget.onArtworkFailed);
  @override Widget build(BuildContext context){
    if(widget.ads.isEmpty)return const SizedBox.shrink();
    final many=widget.ads.length>1;
    return Column(children:[
      Expanded(child:ClipRRect(key:_artworkKey,borderRadius:BorderRadius.circular(17),child:many
        ?Listener(
          onPointerDown:(_){touching=true;restart();},
          onPointerUp:(_){touching=false;restart();},
          onPointerCancel:(_){touching=false;restart();},
          child:PageView.builder(
            controller:controller,physics:const PageScrollPhysics(),
            onPageChanged:(i){resetImpression();setState(()=>current=i%widget.ads.length);},
            itemBuilder:(context,i)=>tile(widget.ads[i%widget.ads.length]),
          ),
        )
        :tile(widget.ads.first))),
      footer(context,many),
    ]);
  }
}
class AdTile extends StatelessWidget {
  final BannerAd ad;
  final bool golden,isSlider;
  final ImageProvider<Object>? artwork;
  final void Function(String,ImageProvider<Object>) onArtworkFailed;
  const AdTile({super.key,required this.ad,this.golden=false,this.isSlider=false,
    required this.artwork,required this.onArtworkFailed});
  Future<void> open(BuildContext context) async{
    final target=ad.target;if(target==null)return;
    AppAnalytics.record('ad_click',ad.id,immediate:true);
    try{
      if(!await launchUrl(target,mode:LaunchMode.externalApplication))throw Exception();
    }catch(_){
      if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح رابط الإعلان')));
    }
  }
  Widget label(BuildContext context,{required bool withPhoto}){
    // Text on real images retains a dark scrim in both themes.
    final light=!withPhoto&&(golden||!isNight(context));
    final color=light?ink:const Color(0xFFF5F4EF);
    final subColor=light?(golden?const Color(0xFF59461E):subtleText(context)):
        const Color(0xFFE4DED0);
    return LayoutBuilder(builder:(context,c){
      final small=!isSlider;
      final titleSize=small?15.0:19.0;
      final subSize=small?10.5:12.0;
      final textScale=MediaQuery.textScalerOf(context);
      // The compact banner uses the available height for the title first.
      final room=c.maxHeight-20;
      final showSubtitle=ad.subtitle.isNotEmpty&&room>=
        textScale.scale(titleSize)*2.5+5+textScale.scale(subSize)*(small?1.3:2.6);
      return Align(alignment:isSlider?AlignmentDirectional.bottomStart:AlignmentDirectional.topStart,
        child:Padding(padding:const EdgeInsets.all(10),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Flexible(flex:small?3:2,child:Text(ad.title,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:color,fontSize:titleSize,fontWeight:FontWeight.w900,height:1.25))),
            if(showSubtitle)...[
              const SizedBox(height:5),
              Flexible(child:Text(ad.subtitle,maxLines:small?1:2,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:subColor,fontSize:subSize,fontWeight:FontWeight.w500,height:1.3))),
            ],
          ]),
        ),
      );
    });
  }
  @override Widget build(BuildContext context){
    final image=artwork;
    final target=ad.target;
    final pictureOnly=ad.imageOnly&&image!=null;
    final dark=isNight(context);
    final fillColor=golden?(dark?gold:const Color(0xFFF4E3BB)):
        (dark?ink:Colors.white);
    final tones=golden
        ?(dark?const [Color(0xFFE8CB8D),Color(0xFFD2AC60)]:
          const [Color(0xFFFFF0D1),Color(0xFFE7CB8B)])
        :(dark?const [Color(0xFF232D2B),Color(0xFF141918)]:
          const [Color(0xFFFFFFFF),Color(0xFFF1ECE1)]);
    final background=Container(
      decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(17),
        border:Border.all(color:golden?accentColor(context).withOpacity(.26):borderColor(context)),
        color:pictureOnly?fillColor:null,
        gradient:pictureOnly?null:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:tones)),
      child:pictureOnly?null:Align(alignment:isSlider?Alignment.topCenter:Alignment.bottomLeft,
        child:Padding(padding:const EdgeInsets.all(8),
          child:Icon(Icons.campaign_outlined,size:isSlider?76:52,
            color:golden?mutedGold.withOpacity(.32):accentColor(context).withOpacity(dark ? .22 : .27)))),
    );
    return Semantics(label:'إعلان: ${ad.title}',button:target!=null,
      child:Material(color:fillColor,borderRadius:BorderRadius.circular(17),clipBehavior:Clip.antiAlias,
        child:InkWell(onTap:target==null?null:()=>open(context),child:Stack(fit:StackFit.expand,children:[
          background,
          if(image!=null)
            if(pictureOnly&&isSlider)
              Stack(fit:StackFit.expand,children:[
                ImageFiltered(imageFilter:ImageFilter.blur(sigmaX:13,sigmaY:13),
                  child:Image(image:image,fit:BoxFit.cover,filterQuality:FilterQuality.low,
                    errorBuilder:(_,__,___){onArtworkFailed(ad.id,image);return background;})),
                ColoredBox(color:fillColor.withOpacity(.48)),
                Image(image:image,fit:BoxFit.contain,filterQuality:FilterQuality.medium,
                  errorBuilder:(_,__,___){onArtworkFailed(ad.id,image);return background;}),
              ])
            else Image(image:image,fit:pictureOnly?BoxFit.contain:BoxFit.cover,
              alignment:Alignment.center,filterQuality:FilterQuality.medium,
              errorBuilder:(_,__,___){onArtworkFailed(ad.id,image);return background;}),
          if(!pictureOnly)...[
            if(image!=null)DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
              begin:isSlider?Alignment.bottomCenter:Alignment.topCenter,
              end:isSlider?Alignment.topCenter:Alignment.bottomCenter,
              colors:const [Color(0xE5101514),Color(0x70101514),Color(0x00101514)],stops:const [0,.55,1]))),
            label(context,withPhoto:image!=null),
          ],
        ])),
      ),
    );
  }
}
// Public Firebase Android client configuration from the matching
// google-services.json. No service-account key or server credential is embedded.
// Keep android/app/google-services.json and its Gradle plugin configured too;
// Android's native FirebaseInitProvider needs them on cold background start.
const _khidmatakFirebaseOptions=FirebaseOptions(
  apiKey:'AIzaSyBJk2cTCsiq2LTkfvz5zJkoYGql9gMaKTA',
  appId:'1:119884327396:android:76cd98fe20c66d44cbfff1',
  messagingSenderId:'119884327396',
  projectId:'khidmatak-40d46',
  storageBucket:'khidmatak-40d46.firebasestorage.app',
);

// Local-only diagnostic information. Never display or log tokens, project
// credentials, tracking codes, or raw exception messages.
class PushDiagnostics {
  final String firebase,permission,token,server,topic;
  final bool busy;
  const PushDiagnostics({this.firebase='لم يبدأ الفحص',this.permission='لم يُفحص',
    this.token='لم يُفحص',this.server='لم يُفحص',this.topic='لم يُفحص',this.busy=false});
  PushDiagnostics copyWith({String? firebase,String? permission,String? token,
    String? server,String? topic,bool? busy})=>PushDiagnostics(
    firebase:firebase??this.firebase,permission:permission??this.permission,
    token:token??this.token,server:server??this.server,topic:topic??this.topic,
    busy:busy??this.busy);
}

String pushDiagnosticError(Object error){
  if(error is TimeoutException)return 'انتهت مهلة الاتصال';
  if(error is http.ClientException)return 'تعذر الاتصال بالشبكة';
  if(error is MissingPluginException)return 'MISSING_PLUGIN';
  if(error is FirebaseException||error is PlatformException){
    final code=error is FirebaseException?error.code:(error as PlatformException).code;
    final message=error is FirebaseException?error.message:(error as PlatformException).message;
    // Only show a known, non-sensitive native failure label, never its message.
    for(final known in const ['SERVICE_NOT_AVAILABLE','FIS_AUTH_ERROR',
      'MISSING_INSTANCEID_SERVICE','AUTHENTICATION_FAILED','TOO_MANY_REGISTRATIONS']){
      if(message?.contains(known)==true)return known;
    }
    final messageLower=(message??'').toLowerCase();
    if(messageLower.contains('failed to load firebaseoptions')||
        messageLower.contains('failed to load firebase options')||
        messageLower.contains('firebaseoptions from resource')){
      return 'FIREBASE_OPTIONS_MISSING';
    }
    if(messageLower.contains('unable to establish connection on channel')||
        code=='channel-error')return 'CHANNEL_ERROR';
    if(messageLower.contains('default firebaseapp is not initialized')||
        messageLower.contains('no firebase app'))return 'NO_DEFAULT_APP';
    const safeCodes={'unknown','unavailable','network-request-failed','no-app',
      'duplicate-app','internal','permission-denied','invalid-argument',
      'failed-precondition','not-found','cancelled','deadline-exceeded',
      'resource-exhausted','unauthenticated','operation-not-allowed',
      'not-initialized','invalid-options','null-error','firebase_core',
      'failed-to-load-firebase-options','invalid-api-key','firebase_messaging'};
    return safeCodes.contains(code)?code:'خطأ في Firebase أو Android';
  }
  return 'خطأ غير متوقع';
}

class Home extends StatefulWidget {
  final SharedPreferences prefs;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;
  const Home({super.key,required this.prefs,required this.mode,required this.onMode});
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab=0;
  String area=allAreas,query='';
  final search=TextEditingController();
  final serviceSearch=TextEditingController();
  final favoriteSearch=TextEditingController();
  String serviceQuery='',favoriteQuery='';
  late Set<String> favorites;
  List<ServiceCategory> categories=[];
  List<BannerAd> ads=[];
  int adRequest=0;
  AppUpdateInfo? _availableUpdate;
  int? _dismissedUpdateBuild;
  bool _checkingUpdate=false;
  final ValueNotifier<UpdateCheckState> _updateCheckState=ValueNotifier(const UpdateCheckState());
  final ValueNotifier<NoticeInbox> _noticeInbox=ValueNotifier(const NoticeInbox());
  final ValueNotifier<PushDiagnostics> _pushDiagnostics=ValueNotifier(const PushDiagnostics());
  // FCM is Android-only for this release. Firebase setup and token sync
  // are optional asynchronous side work; the directory never waits for them.
  static const _pushPublicTopic='khidmatak_all';
  static const _pushPromptKey='kh_push_permission_requested_v1';
  static const _pushSecretKey='kh_push_installation_secret_v1';
  bool _pushInitialized=false,_pushInitializing=false,_pushSyncing=false;
  bool _pushSyncAgain=false,_pushRefreshPending=false,_noticePageOpen=false;
  bool _pushTapPending=false;
  DateTime? _pushNextSync;
  String? _pushTopicToken;
  StreamSubscription<RemoteMessage>? _pushForegroundSubscription,_pushOpenedSubscription;
  StreamSubscription<String>? _pushTokenSubscription;
  Timer? _pushStartTimer,_pushRefreshTimer;
  final Set<String> _pushSeen={};
  bool _loadingNotices=false,_publicNoticesFailed=false,_decisionNoticesFailed=false;
  List<AppNotice> _publicNotices=const [];
  final Map<String,ApplicationDecisionNotice> _decisionNotices={};
  DateTime? _lastDecisionPoll;
  String get _decisionCacheKey=>'khidmatak.private.application_notices.v1.$apiUrl';
  bool _maintenanceMode=false;
  bool _serviceStatusKnown=false;
  bool _foreground=true;
  String _maintenanceMessage='';
  Timer? _statusTimer,_slowDirectoryTimer;
  bool _slowDirectory=false;
  final Set<int> _visitedTabs={0};
  bool loading=true;
  bool _refreshingDirectory=false;
  int _syncFailures=0;
  DateTime? _nextSync;
  int _homeVisible=20,_favoritesVisible=20;
  bool get _retryDue=>_nextSync==null||!DateTime.now().isBefore(_nextSync!);
  void _scheduleSyncRetry(){
    _syncFailures=(_syncFailures+1).clamp(1,5).toInt();
    final seconds=(30*(1<<_syncFailures)).clamp(60,300).toInt();
    _nextSync=DateTime.now().add(Duration(seconds:seconds+Random().nextInt(21)));
  }
  bool _loadingAds=false,_adsFailed=false,_adsCached=false;
  DateTime? _adsAt,_noticesAt;
  late final LocalDataCache _cache;
  final ValueNotifier<DirectorySnapshot?> _directory=ValueNotifier(null);
  String? error;
  bool get demo=>!Directory.configured;
  @override void initState(){
    super.initState();
    favorites=(widget.prefs.getStringList('favorites')??[]).toSet();
    _noticeInbox.value=NoticeInbox(readIds:(widget.prefs.getStringList('notice_read_ids')??[]).toSet());
    // Migrate old saved selections: an unsupported region falls back to all
    // supported northern areas; existing favorite IDs are not deleted.
    final previousProvince=widget.prefs.getString('province');
    area=previousProvince!=null&&previousProvince!='جميع المحافظات'&&!isBasraProvince(previousProvince)
      ?allAreas:validRegionFilter(widget.prefs.getString('area'));
    unawaited(widget.prefs.remove('province'));
    unawaited(widget.prefs.setString('area',area));
    WidgetsBinding.instance.addObserver(this);
    _foreground=WidgetsBinding.instance.lifecycleState==null ||
        WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    _cache=LocalDataCache(widget.prefs);
    if(!demo){
      _restoreCache();
      _restoreDecisionNotices();
      _publishNotices();
    }
    ApplicationTrackingStore.changes.addListener(_trackingCodesChanged);
    // Let the first frame and the existing splash finish before Android asks.
    _pushStartTimer=Timer(const Duration(milliseconds:1300),(){
      if(mounted&&_foreground)unawaited(_ensurePush());
    });
    unawaited(load());
    _statusTimer=Timer.periodic(Duration(seconds:55+Random().nextInt(21)),(_){
      if(!_foreground||!mounted)return;
      unawaited(AppHealth.flush());
      unawaited(_ensurePush());
      // The inbox does not depend on a successfully downloaded directory.
      // Status checks only run while the app is in the foreground.
      unawaited(loadNotices());
      unawaited(checkForUpdate());
      final snapshot=_directory.value;
      final refreshDue=!demo&&!LocalDataCache.fresh(snapshot?.updatedAt,const Duration(minutes:5));
      if(snapshot?.cached==true||error!=null||_adsFailed||refreshDue){
        if(_retryDue)unawaited(load(automatic:true)); // Spread retries after network failure.
      }
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    _foreground=state==AppLifecycleState.resumed;
    if(_foreground&&mounted){
      unawaited(_ensurePush());
      if(_pushRefreshPending)_schedulePushRefresh();
      if(_pushTapPending)_openPushInbox();
      unawaited(AppHealth.flush());
      unawaited(loadNotices());
      unawaited(checkForUpdate());
      final snapshot=_directory.value;
      // Do not download the full directory and advert list again just because
      // the customer briefly switched to the phone dialer or WhatsApp.
      // Keep failure recovery, manual refresh and the regular sync unchanged.
      final recent=!demo&&snapshot!=null&&!snapshot.cached&&error==null&&!_adsFailed&&
        LocalDataCache.fresh(snapshot.updatedAt,const Duration(seconds:60))&&
        LocalDataCache.fresh(_adsAt,const Duration(seconds:60));
      if(!recent&&_retryDue)unawaited(load(automatic:true));
    }
  }
  @override void dispose(){
    _statusTimer?.cancel();
    _slowDirectoryTimer?.cancel();
    _pushStartTimer?.cancel();
    _pushRefreshTimer?.cancel();
    unawaited(_pushForegroundSubscription?.cancel()??Future<void>.value());
    unawaited(_pushOpenedSubscription?.cancel()??Future<void>.value());
    unawaited(_pushTokenSubscription?.cancel()??Future<void>.value());
    ApplicationTrackingStore.changes.removeListener(_trackingCodesChanged);
    _noticeInbox.dispose();
    _pushDiagnostics.dispose();
    _updateCheckState.dispose();
    _directory.dispose();
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    serviceSearch.dispose();
    favoriteSearch.dispose();
    super.dispose();
  }
  bool get _pushSupported=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android&&!demo;
  void _setPushDiagnostic({String? firebase,String? permission,String? token,
    String? server,String? topic,bool? busy}){
    if(!mounted)return;
    _pushDiagnostics.value=_pushDiagnostics.value.copyWith(firebase:firebase,
      permission:permission,token:token,server:server,topic:topic,busy:busy);
  }
  Future<void> _ensurePush({bool force=false}) async{
    if(!mounted||!_foreground)return;
    if(!_pushSupported){
      _setPushDiagnostic(firebase:demo?'قاعدة البيانات غير مرتبطة':'غير مدعوم على هذا الجهاز');
      return;
    }
    if(_pushInitialized){await _syncPushRegistration(force:force);return;}
    if(_pushInitializing)return;
    if(!force&&_pushNextSync!=null&&DateTime.now().isBefore(_pushNextSync!))return;
    _pushInitializing=true;
    _pushDiagnostics.value=const PushDiagnostics(firebase:'جارٍ التهيئة المباشرة...',busy:true);
    bool coreReady=false;
    try{
      // Explicit Android client options remove reliance on auto-detecting
      // resources during Dart initialization. Reuse a matching default app.
      final app=await Firebase.initializeApp(options:_khidmatakFirebaseOptions)
        .timeout(const Duration(seconds:20));
      if(!mounted)return;
      if(app.options.projectId!=_khidmatakFirebaseOptions.projectId||
          app.options.appId!=_khidmatakFirebaseOptions.appId||
          app.options.messagingSenderId!=_khidmatakFirebaseOptions.messagingSenderId){
        _setPushDiagnostic(firebase:'إعداد Firebase غير مطابق للمشروع');
        _pushNextSync=DateTime.now().add(const Duration(minutes:5));
        return;
      }
      coreReady=true;
      final messaging=FirebaseMessaging.instance;
      _pushForegroundSubscription=FirebaseMessaging.onMessage.listen(
        (message)=>_receivePush(message,opened:false),onError:(Object _){});
      _pushOpenedSubscription=FirebaseMessaging.onMessageOpenedApp.listen(
        (message)=>_receivePush(message,opened:true),onError:(Object _){});
      _pushTokenSubscription=messaging.onTokenRefresh.listen((_) {
        _pushTopicToken=null;
        _pushNextSync=null;
        if(mounted&&_foreground)unawaited(_syncPushRegistration(force:true));
      },onError:(Object _){});
      _pushInitialized=true;
      _pushNextSync=null;
      _setPushDiagnostic(firebase:'تمت التهيئة');
      // Opening a previous OS notification is independent of registration.
      unawaited(_readInitialPush(messaging));
    }catch(error){
      final stage=coreReady?'تعذر تفعيل المراسلة':'تعذر التهيئة المباشرة';
      _setPushDiagnostic(firebase:'$stage: ${pushDiagnosticError(error)}');
      _pushNextSync=DateTime.now().add(const Duration(minutes:5));
      if(!_pushInitialized){
        unawaited(_pushForegroundSubscription?.cancel()??Future<void>.value());
        unawaited(_pushOpenedSubscription?.cancel()??Future<void>.value());
        unawaited(_pushTokenSubscription?.cancel()??Future<void>.value());
        _pushForegroundSubscription=null;
        _pushOpenedSubscription=null;
        _pushTokenSubscription=null;
      }
    }finally{
      _pushInitializing=false;
      _setPushDiagnostic(busy:false);
    }
    if(mounted&&_pushInitialized)await _syncPushRegistration(force:force);
  }
  Future<void> _readInitialPush(FirebaseMessaging messaging) async{
    try{
      final initial=await messaging.getInitialMessage().timeout(const Duration(seconds:10));
      if(mounted&&initial!=null)_receivePush(initial,opened:true);
    }catch(_){}
  }
  Future<void> _syncPushRegistration({bool force=false}) async{
    if(!mounted||!_foreground||!_pushInitialized)return;
    if(_pushSyncing){if(force)_pushSyncAgain=true;return;}
    if(!force&&_pushNextSync!=null&&DateTime.now().isBefore(_pushNextSync!))return;
    _pushSyncing=true;
    _pushNextSync=DateTime.now().add(const Duration(minutes:3));
    _pushDiagnostics.value=const PushDiagnostics(firebase:'تمت التهيئة',permission:'جارٍ التحقق...',busy:true);
    final prefs=widget.prefs;
    try{
      final messaging=FirebaseMessaging.instance;
      NotificationSettings settings;
      try{
        settings=await messaging.getNotificationSettings().timeout(const Duration(seconds:10));
        if(!mounted)return;
        if(settings.authorizationStatus!=AuthorizationStatus.authorized&&
            settings.authorizationStatus!=AuthorizationStatus.provisional&&
            prefs.getBool(_pushPromptKey)!=true&&_foreground){
          if(await prefs.setBool(_pushPromptKey,true)&&mounted){
            settings=await messaging.requestPermission(alert:true,badge:true,sound:true);
          }
        }
      }catch(error){
        _setPushDiagnostic(permission:'تعذر الفحص: ${pushDiagnosticError(error)}');
        return;
      }
      if(!mounted)return;
      final allowed=settings.authorizationStatus==AuthorizationStatus.authorized||
          settings.authorizationStatus==AuthorizationStatus.provisional;
      var secret=prefs.getString(_pushSecretKey);
      _setPushDiagnostic(permission:allowed?'مسموح':'غير مسموح - فعّل الإشعارات من إعدادات الهاتف');
      if(!allowed){
        final hadTopic=_pushTopicToken!=null;
        _pushTopicToken=null;
        _setPushDiagnostic(token:'متوقف بسبب الإذن',server:'لا يوجد تسجيل جديد',topic:'متوقف بسبب الإذن');
        if(secret!=null&&normalizeApplicationTrackingCode(secret)==secret){
          await _writePushRegistration(secret,null,const <String>[]);
          // Remove public-topic membership where a previous registration may exist.
          try{
            await messaging.unsubscribeFromTopic(_pushPublicTopic).timeout(const Duration(seconds:12));
            _setPushDiagnostic(topic:'تم إلغاء الاشتراك');
          }catch(error){
            _setPushDiagnostic(topic:'تعذر إلغاء الاشتراك: ${pushDiagnosticError(error)}');
          }
        }else if(hadTopic){
          try{
            await messaging.unsubscribeFromTopic(_pushPublicTopic).timeout(const Duration(seconds:12));
            _setPushDiagnostic(topic:'تم إلغاء الاشتراك');
          }catch(error){
            _setPushDiagnostic(topic:'تعذر إلغاء الاشتراك: ${pushDiagnosticError(error)}');
          }
        }
        _pushNextSync=DateTime.now().add(const Duration(minutes:5));
        return;
      }
      if(secret==null||normalizeApplicationTrackingCode(secret)!=secret){
        try{
          final generated=createApplicationTrackingCode();
          if(!await prefs.setString(_pushSecretKey,generated)){
            _setPushDiagnostic(server:'تعذر حفظ معرّف التثبيت');
            return;
          }
          secret=generated;
        }catch(error){
          _setPushDiagnostic(server:'تعذر حفظ معرّف التثبيت: ${pushDiagnosticError(error)}');
          return;
        }
      }
      if(secret==null||!mounted){
        _setPushDiagnostic(server:'معرّف التثبيت غير متاح');
        return;
      }
      final registrationSecret=secret;
      _setPushDiagnostic(token:'جارٍ طلب رمز الجهاز...');
      String? token;
      try{
        token=await messaging.getToken().timeout(const Duration(seconds:25));
      }catch(error){
        _setPushDiagnostic(token:'تعذر الحصول على الرمز: ${pushDiagnosticError(error)}');
        return;
      }
      if(!mounted)return;
      if(token==null||token.isEmpty){
        _setPushDiagnostic(token:'لم يُرجع Firebase رمزاً');
        return;
      }
      _setPushDiagnostic(token:'تم الحصول على الرمز');
      // Register first. A public topic failure must never block the private
      // server registration, and an RPC failure must not block public topics.
      final ok=await _writePushRegistration(registrationSecret,token,ApplicationTrackingStore.fromPrefs(prefs));
      if(!mounted)return;
      bool topicOk=_pushTopicToken==token;
      if(!topicOk){
        _setPushDiagnostic(topic:'جارٍ الاشتراك...');
        try{
          await messaging.subscribeToTopic(_pushPublicTopic).timeout(const Duration(seconds:20));
          _pushTopicToken=token;
          topicOk=true;
        }catch(error){
          _setPushDiagnostic(topic:'تعذر الاشتراك: ${pushDiagnosticError(error)}');
        }
      }
      if(topicOk)_setPushDiagnostic(topic:'تم الاشتراك');
      if(ok&&topicOk)_pushNextSync=DateTime.now().add(const Duration(minutes:20));
    }catch(error){
      _setPushDiagnostic(server:'تعذر إكمال الفحص: ${pushDiagnosticError(error)}');
    }finally{
      _pushSyncing=false;
      _setPushDiagnostic(busy:false);
      if(_pushSyncAgain){
        _pushSyncAgain=false;
        if(mounted&&_foreground)unawaited(_syncPushRegistration(force:true));
        else _pushNextSync=null;
      }
    }
  }
  Future<bool> _writePushRegistration(String secret,String? token,List<String> codes) async{
    final client=http.Client();
    _setPushDiagnostic(server:token==null?'جارٍ إلغاء التسجيل...':'جارٍ التسجيل...');
    try{
      final r=await client.post(Directory.endpoint('rpc/khidmatak_register_push_device'),
        headers:Directory.headers,body:jsonEncode({
          'p_installation_secret':secret,'p_token':token,'p_build':appReleaseBuild,'p_tracking_codes':codes,
        })).timeout(const Duration(seconds:15));
      if(r.statusCode==200){
        if(jsonDecode(r.body)==true){
          _setPushDiagnostic(server:token==null?'تم إلغاء التسجيل (200)':'تم التسجيل (200)');
          return true;
        }
        _setPushDiagnostic(server:'رفض التسجيل (200)');
        return false;
      }
      // Only surface HTTP status and a structured SQL/PostgREST code.
      String suffix='';
      try{
        final data=jsonDecode(r.body);
        final code=data is Map?data['code']:null;
        if(code is String&&RegExp(r'^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$').hasMatch(code)){
          suffix=' - $code';
        }
      }catch(_){}
      _setPushDiagnostic(server:'خطأ HTTP ${r.statusCode}$suffix');
      return false;
    }catch(error){
      _setPushDiagnostic(server:'تعذر الاتصال: ${pushDiagnosticError(error)}');
      return false;
    }finally{client.close();}
  }
  void _receivePush(RemoteMessage message,{required bool opened}){
    if(!mounted)return;
    final build=int.tryParse(message.data['build']?.toString()??'');
    if(message.data['kind']=='update'&&build!=null&&build<=appReleaseBuild)return;
    final id=message.messageId;
    if(!opened&&id!=null&&!_pushSeen.add(id))return;
    if(_pushSeen.length>100)_pushSeen.remove(_pushSeen.first);
    // FCM is a wakeup hint, not a trusted source of decisions or download links.
    // Always re-fetch the normal protected inbox/RPC; never act on push URLs.
    _pushRefreshPending=true;
    _schedulePushRefresh();
    if(opened){
      _pushTapPending=true;
      _openPushInbox();
    }else if(_foreground){
      final messenger=ScaffoldMessenger.maybeOf(context);
      if(messenger!=null){
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(SnackBar(content:const Text('لديك إشعار جديد من خدماتك'),
          action:SnackBarAction(label:'عرض',onPressed:openNotices)));
      }
    }
  }
  void _openPushInbox(){
    if(!mounted||!_foreground||!_pushTapPending)return;
    _pushTapPending=false;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted)return;
      if(!_foreground){_pushTapPending=true;return;}
      openNotices();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  void _schedulePushRefresh(){
    if(!mounted||!_foreground||!_pushRefreshPending||_pushRefreshTimer!=null)return;
    _pushRefreshTimer=Timer(const Duration(milliseconds:700),(){
      _pushRefreshTimer=null;
      if(!mounted||!_foreground)return;
      if(_loadingNotices||_checkingUpdate){_schedulePushRefresh();return;}
      _pushRefreshPending=false;
      _lastDecisionPoll=null;
      unawaited(loadNotices(manual:true));
    });
  }
  // Restore validated snapshots before the first frame; never invent demo
  // records on a failed live connection or treat an empty successful list as an error.
  void _restoreCache(){
    final status=_cache.read('maintenance');
    if(status!=null){
      _maintenanceMode=status.data['enabled']==true;
      _maintenanceMessage=status.data['message'] is String?status.data['message'] as String:'';
      _serviceStatusKnown=true;
    }
    final saved=_cache.read('directory',lifetime:LocalDataCache.directoryLifetime);
    if(saved!=null){
      try{
        final c=LocalDataCache.rows(saved.data['categories']).map(ServiceCategory.fromJson).toList();
        final t=_orderedTechnicians(LocalDataCache.rows(saved.data['technicians']));
        _setDirectory(DirectorySnapshot(c,t,saved.savedAt,cached:true,revision:saved.data['revision'] is String?saved.data['revision'] as String:null));
        _serviceStatusKnown=true;
      }catch(_){debugPrint('KHIDMATAK: ignoring invalid directory cache');}
    }
    final savedAds=_cache.read('ads',lifetime:LocalDataCache.adsLifetime);
    if(savedAds!=null){
      try{
        ads=LocalDataCache.rows(savedAds.data['rows']).map(BannerAd.fromJson)
          .where((ad)=>ad.placement=='slider').take(adLimitPerPlacement).toList();
        _adsAt=savedAds.savedAt;_adsCached=true;
      }catch(_){}
    }
    final savedNotices=_cache.read('notices',lifetime:LocalDataCache.directoryLifetime);
    if(savedNotices!=null){
      try{
        final notices=LocalDataCache.rows(savedNotices.data['rows']).map(AppNotice.fromJson).toList();
        _noticesAt=savedNotices.savedAt;
        _publicNotices=notices;
        _publicNoticesFailed=true;
      }catch(_){}
    }
  }
  List<Technician> _orderedTechnicians(List<Map<String,dynamic>> rows){
    final fetched=rows.where((row)=>row['province'] is String&&row['area'] is String&&
      isNorthBasraRegion(row['province'] as String,row['area'] as String)).map(Technician.fromJson).toList();
    return [...fetched.where((x)=>x.featured),...fetched.where((x)=>!x.featured)];
  }
  void _setDirectory(DirectorySnapshot? snapshot){
    // Apply the same coverage rule to every source, including legacy cache
    // and demo data, so favorites and detail routes cannot show outside rows.
    final previous=_directory.value;
    DirectorySnapshot? scoped=null;
    if(snapshot!=null){
      if(previous!=null&&identical(snapshot.categories,previous.categories)&&
          identical(snapshot.technicians,previous.technicians)){
        // Metadata-only refresh or offline fallback; share the existing index.
        scoped=previous.withStatus(snapshot.updatedAt,cached:snapshot.cached,revision:snapshot.revision);
      }else{
        scoped=DirectorySnapshot(List<ServiceCategory>.unmodifiable(snapshot.categories),
          List<Technician>.unmodifiable(snapshot.technicians.where((t)=>isNorthBasraRegion(t.province,t.area))),
          snapshot.updatedAt,cached:snapshot.cached,revision:snapshot.revision);
      }
    }
    categories=scoped?.categories??[];
    _directory.value=scoped;
    if(scoped!=null){
      loading=false;
      area=validRegionFilter(area);
    }
  }
  Future<void> loadAds() async {
    if(!mounted||demo||_loadingAds)return;
    _loadingAds=true;
    final request=++adRequest;
    try{
      final rows=await Directory.getRows('ads',{
        'select':'id,title,subtitle,image_url,target_url,image_only,placement',
        'active':'eq.true','placement':'eq.slider',
        'order':'sort_order.asc,id.asc','limit':'$adLimitPerPlacement',
      },requestTimeout:const Duration(seconds:10));
      final next=rows.map(BannerAd.fromJson).where((ad)=>ad.placement=='slider')
        .take(adLimitPerPlacement).toList();
      if(mounted && request==adRequest){
        final now=DateTime.now();
        setState((){ads=next;_adsAt=now;_adsFailed=false;_adsCached=false;});
        unawaited(_cache.write('ads',{'rows':rows},now));
      }
    }catch(e){
      // Keep recent cached ads only; stale promotions must not persist forever.
      if(mounted && request==adRequest)setState((){
        _adsFailed=true;_adsCached=true;
        if(LocalDataCache.accessDenied(e)||!LocalDataCache.fresh(_adsAt,LocalDataCache.adsLifetime)){
          ads=[];_adsAt=null;unawaited(_cache.clear('ads'));
        }
      });
      debugPrint('KHIDMATAK: ads unavailable');
    }finally{_loadingAds=false;}
  }
  void _publishNotices(){
    if(!mounted)return;
    final codes=ApplicationTrackingStore.fromPrefs(widget.prefs).toSet();
    final decisions=<AppNotice>[
      for(final entry in _decisionNotices.entries)
        if(codes.contains(entry.key))entry.value.toNotice(entry.key),
    ]..sort((a,b)=>(b.createdAt??DateTime.fromMillisecondsSinceEpoch(0))
      .compareTo(a.createdAt??DateTime.fromMillisecondsSinceEpoch(0)));
    final update=_availableUpdate;
    final items=<AppNotice>[
      if(update!=null&&update.build>appReleaseBuild&&update.download!=null)
        AppNotice(id:'update:${update.build}',kind:'update',
          title:'يتوفر تحديث جديد',message:'الإصدار ${update.version}'
            '${update.message.isEmpty?'':'\n${update.message}'}'),
      ...decisions,..._publicNotices,
    ];
    _noticeInbox.value=NoticeInbox(items:items,readIds:_noticeInbox.value.readIds,
      loading:_loadingNotices,failed:_publicNoticesFailed||_decisionNoticesFailed);
  }
  void _restoreDecisionNotices(){
    try{
      final raw=widget.prefs.getString(_decisionCacheKey);
      if(raw==null)return;
      final data=jsonDecode(raw);
      if(data is! Map)return;
      // Only restore entries whose owner capability remains saved locally.
      for(final code in ApplicationTrackingStore.fromPrefs(widget.prefs)){
        final record=ApplicationDecisionNotice.fromLocal(data[code]);
        if(record!=null)_decisionNotices[code]=record;
      }
    }catch(_){}
    unawaited(_saveDecisionNotices());
  }
  Future<void> _saveDecisionNotices() async{
    final codes=ApplicationTrackingStore.fromPrefs(widget.prefs).toSet();
    _decisionNotices.removeWhere((code,_)=>!codes.contains(code));
    try{
      if(_decisionNotices.isEmpty)await widget.prefs.remove(_decisionCacheKey);
      else await widget.prefs.setString(_decisionCacheKey,jsonEncode({
        for(final e in _decisionNotices.entries)e.key:e.value.toLocal(),
      }));
    }catch(_){}
  }
  void _trackingCodesChanged(){
    if(!mounted)return;
    _lastDecisionPoll=null;
    _pushNextSync=null;
    if(_pushInitialized&&_foreground)unawaited(_syncPushRegistration(force:true));
    if(ApplicationTrackingStore.fromPrefs(widget.prefs).isEmpty)_decisionNoticesFailed=false;
    // Forgetting a capability removes both its notification and local cache.
    unawaited(_saveDecisionNotices());
    _publishNotices();
    if(_foreground)unawaited(loadNotices());
  }
  Future<void> _loadPublicNotices() async {
    try{
      final rows=await Directory.getRows('khidmatak_notices',{
        'select':'id,title,message,kind,created_at','active':'eq.true',
        'order':'created_at.desc,id.desc','limit':'100',
      },requestTimeout:const Duration(seconds:8));
      if(!mounted)return;
      _publicNotices=rows.map(AppNotice.fromJson).toList();
      _noticesAt=DateTime.now();
      _publicNoticesFailed=false;
      unawaited(_cache.write('notices',{'rows':rows},_noticesAt!));
    }catch(e){
      if(mounted){
        final keep=!LocalDataCache.accessDenied(e)&&LocalDataCache.fresh(_noticesAt,LocalDataCache.directoryLifetime);
        if(!keep){_publicNotices=const [];_noticesAt=null;unawaited(_cache.clear('notices'));}
        _publicNoticesFailed=true;
      }
    }finally{if(mounted)_publishNotices();}
  }
  Future<void> _refreshApplicationNotices({required bool manual}) async{
    final codes=ApplicationTrackingStore.fromPrefs(widget.prefs);
    if(codes.isEmpty){
      _decisionNoticesFailed=false;
      if(_decisionNotices.isNotEmpty)await _saveDecisionNotices();
      return;
    }
    // Poll pending applications approximately every 2–3 minutes, and known
    // decisions less often. Refreshing the inbox permits a sooner check.
    final unresolved=codes.any((code)=>!_decisionNotices.containsKey(code));
    final minimum=manual?const Duration(seconds:15):
      unresolved?const Duration(minutes:2):const Duration(minutes:10);
    final last=_lastDecisionPoll;
    if(last!=null&&DateTime.now().difference(last)<minimum)return;
    _lastDecisionPoll=DateTime.now();
    _decisionNoticesFailed=false;
    final client=http.Client();
    try{
      for(final code in codes){
        if(!mounted||!_foreground)break;
        if(!ApplicationTrackingStore.fromPrefs(widget.prefs).contains(code))continue;
        // The existing protected tracking RPC verifies the random code.
        // Never put this code in a public notification, URL, log or read ID.
        final response=await client.post(Directory.endpoint('rpc/khidmatak_application_tracking'),
          headers:Directory.headers,body:jsonEncode({'p_tracking_code':code}))
          .timeout(const Duration(seconds:8));
        if(!mounted)return;
        if(response.statusCode!=200){
          _decisionNoticesFailed=true;
          break; // Avoid hammering the server on errors or rate limits.
        }
        final result=ApplicationTrackingResult.parse(jsonDecode(response.body));
        if(!ApplicationTrackingStore.fromPrefs(widget.prefs).contains(code))continue;
        if(result.status=='approved'||result.status=='rejected'){
          _decisionNotices[code]=ApplicationDecisionNotice.fromResult(result,_decisionNotices[code]);
        }else{
          _decisionNotices.remove(code);
        }
        _publishNotices();
      }
    }catch(_){if(mounted)_decisionNoticesFailed=true;}
    finally{
      client.close();
      if(mounted){
        await _saveDecisionNotices();
        if(mounted)_publishNotices();
      }
    }
  }
  Future<void> loadNotices({bool manual=false}) async {
    if(!mounted||demo||!_foreground||_loadingNotices)return;
    _loadingNotices=true;_publishNotices();
    try{
      await Future.wait<void>([
        if(manual||_publicNoticesFailed||!LocalDataCache.fresh(_noticesAt,const Duration(seconds:60)))
          _loadPublicNotices(),
        _refreshApplicationNotices(manual:manual),
        if(manual)checkForUpdate(showFeedback:false),
      ]);
    }finally{
      _loadingNotices=false;
      if(mounted)_publishNotices();
    }
  }
  void markNoticesRead(Iterable<String> ids){
    if(!mounted)return;
    final old=_noticeInbox.value;
    final readIds=<String>{...ids,...old.readIds}.take(1000).toSet();
    _noticeInbox.value=NoticeInbox(items:old.items,readIds:readIds,loading:old.loading,failed:old.failed);
    unawaited(saveNoticeReads(readIds));
  }
  Future<void> saveNoticeReads(Set<String> ids) async {
    try{await widget.prefs.setStringList('notice_read_ids',ids.toList());}catch(_){}
  }
  void openNotices(){
    if(!mounted)return;
    unawaited(loadNotices(manual:true));
    if(_noticePageOpen)return;
    _noticePageOpen=true;
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NoticeCenter(
      inbox:_noticeInbox,onRefresh:()=>loadNotices(manual:true),onRead:markNoticesRead,
      pushDiagnostics:_pushDiagnostics,onPushCheck:()=>_ensurePush(force:true),
      onAction:(notice){
        if(notice.kind=='update'){openUpdatesPage();return;}
        final code=notice.trackingCode;
        if(notice.kind=='application'&&code!=null&&
            ApplicationTrackingStore.fromPrefs(widget.prefs).contains(code)){
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>ApplicationTrackingPage(initialCode:code)));
        }
      },
    ))).whenComplete((){_noticePageOpen=false;});
  }
  Future<void> load({bool automatic=false}) async {
    if(!mounted||_refreshingDirectory||(automatic&&!_retryDue))return;
    _refreshingDirectory=true;
    final coldStart=_directory.value==null;
    setState((){loading=coldStart;error=null;_slowDirectory=false;});
    _slowDirectoryTimer?.cancel();
    if(coldStart)_slowDirectoryTimer=Timer(const Duration(seconds:4),(){
      if(mounted&&_refreshingDirectory&&_directory.value==null)setState(()=>_slowDirectory=true);
    });
    final refreshAds=!automatic||_adsFailed||!LocalDataCache.fresh(_adsAt,const Duration(minutes:10));
    final refreshNotices=!automatic||_noticeInbox.value.failed||!LocalDataCache.fresh(_noticesAt,const Duration(minutes:2));
    // Prioritize the directory and the maintenance check on every refresh.
    // Cached public data is immediately usable under the existing maintenance
    // policy. Ads, notices and queued diagnostics wait for the critical reads.
    unawaited(checkForUpdate());
    try{
      if(demo){
        if(mounted)setState(()=>_setDirectory(DirectorySnapshot(demoCategories,demoTechnicians,null)));
        return;
      }
      // Server revision changes whenever a category or technician is modified.
      // The usual refresh fetches just a small revision token, not all profiles.
      final before=await Directory.revision(timeout:Duration(milliseconds:coldStart?2500:5000));
      final previous=_directory.value;
      if(before!=null&&previous!=null&&previous.revision==before){
        if(!mounted)return;
        final now=DateTime.now();
        setState((){
          _setDirectory(DirectorySnapshot(previous.categories,previous.technicians,now,revision:before));
          error=null;_syncFailures=0;_nextSync=null;
        });
        // Refresh the disk cache age at most daily to avoid unnecessary writes.
        final saved=_cache.read('directory');
        if(saved!=null&&saved.data['revision']==before&&!LocalDataCache.fresh(saved.savedAt,const Duration(days:1))){
          unawaited(_cache.write('directory',saved.data,now));
        }
        return;
      }
      // A known changed revision invalidates this snapshot. When its optional
      // probe is temporarily unavailable, retain a usable unversioned snapshot
      // so the next refresh will read and verify the actual rows again.
      final results=await Future.wait([
        Directory.categoryRows(),Directory.technicianRows(),
      ],eagerError:true).timeout(const Duration(seconds:75));
      final after=before==null?null:await Directory.revision();
      if(before!=null&&after!=null&&before!=after)throw const FormatException('Directory changed during sync');
      final c=results[0].map(ServiceCategory.fromJson).toList();
      final t=_orderedTechnicians(results[1]);
      if(!mounted)return;
      final now=DateTime.now();
      setState((){
        _setDirectory(DirectorySnapshot(c,t,now,revision:after));
        error=null;_syncFailures=0;_nextSync=null;
      });
      unawaited(_cache.write('directory',{'categories':results[0],'technicians':results[1],'revision':after},now));
    }catch(e){
      _scheduleSyncRetry();
      final code=AppHealth.directoryCode(e);
      if(e is! DirectoryRateLimited)AppHealth.record(code);
      final detail=e is DirectoryRateLimited?'الخادم مشغول حالياً. حاول بعد قليل.':AppHealth.message(code);
      if(!mounted)return;
      final previous=_directory.value;
      setState((){
        loading=false;
        if(previous!=null&&!LocalDataCache.accessDenied(e)&&LocalDataCache.fresh(previous.updatedAt,LocalDataCache.directoryLifetime)){
          _setDirectory(DirectorySnapshot(previous.categories,previous.technicians,previous.updatedAt,cached:true,revision:previous.revision));
          error=null;
        }else{
          _setDirectory(null);error='$detail\n$code';unawaited(_cache.clear('directory'));
        }
      });
    }finally{
      _refreshingDirectory=false;
      _slowDirectoryTimer?.cancel();
      if(mounted){
        setState((){loading=false;_slowDirectory=false;});
        if(_directory.value!=null&&!demo&&refreshAds)unawaited(loadAds());
        if(!demo&&refreshNotices)unawaited(loadNotices());
        unawaited(AppHealth.flush());
      }
    }
  }
  void openUpdatesPage(){
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_)=>AppUpdatesPage(
        state:_updateCheckState,
        onCheck:()=>checkForUpdate(manual:true,showFeedback:false),
        onDownload:openAvailableUpdate,
      )));
    // Opening the page immediately checks, or joins the existing background
    // check without issuing a second network request.
    unawaited(checkForUpdate(manual:true,showFeedback:false));
  }
  Future<void> checkForUpdate({bool manual=false,bool maintenanceRetry=false,bool showFeedback=true}) async{
    if(_checkingUpdate||!mounted)return;
    if(!Directory.configured){
      if(!_serviceStatusKnown)setState(()=>_serviceStatusKnown=true);
      _updateCheckState.value=const UpdateCheckState(error:'التحقق غير متاح في النسخة غير المتصلة بالخادم.');
      if(manual&&showFeedback)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('التحقق غير متاح في النسخة غير المتصلة بالخادم.')));
      return;
    }
    setState(()=>_checkingUpdate=true);
    _updateCheckState.value=const UpdateCheckState(checking:true);
    try{
      final info=await AppUpdateInfo.fetch();
      if(!mounted)return;
      final newer=info.build>appReleaseBuild;
      final enteringMaintenance=info.maintenanceMode&&!_maintenanceMode;
      final leavingMaintenance=!info.maintenanceMode&&_maintenanceMode;
      setState((){
        _availableUpdate=newer&&info.download!=null?info:null;
        _maintenanceMode=info.maintenanceMode;
        _maintenanceMessage=info.maintenanceMessage;
        if(enteringMaintenance&&tab!=2&&tab!=4)tab=0;
        if(manual)_dismissedUpdateBuild=null;
      });
      // The build number is a stable local notification ID; an already read
      // update does not increment the badge again on periodic checks.
      _publishNotices();
      // Close open directory routes when maintenance begins. This is a UI gate,
      // not a server-side data access restriction or an outage simulation.
      if(enteringMaintenance)Navigator.of(context).popUntil((route)=>route.isFirst);
      unawaited(_cache.write('maintenance',{'enabled':info.maintenanceMode,'message':info.maintenanceMessage},DateTime.now()));
      if(leavingMaintenance&&!_refreshingDirectory)unawaited(load());
      _updateCheckState.value=info.buildKnown
        ?UpdateCheckState(info:info)
        :const UpdateCheckState(error:'لم يتم ضبط رقم الإصدار المنشور في الخادم بعد.');
      if(manual&&showFeedback){
        if(newer&&info.download!=null){
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:Text('يتوفر تحديث جديد: ${info.version}'),
            action:SnackBarAction(label:'تحميل',onPressed:openAvailableUpdate),
          ));
        }else{
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:Text(!info.buildKnown?'لم يتم ضبط رقم الإصدار المنشور في الخادم بعد.':
                newer?'يوجد إصدار أحدث لكن رابط التحميل لم يُضف بعد.':'لا يوجد تحديث متاح حالياً.'),
          ));
        }
      }
    }catch(_){
      if(!mounted)return;
      _updateCheckState.value=const UpdateCheckState(error:'تحقق من اتصال الإنترنت وحاول مرة أخرى.');
      if((manual&&showFeedback)||maintenanceRetry)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text(maintenanceRetry?'تعذر التحقق من حالة الصيانة. حاول لاحقاً.'
            :'تعذر التحقق من التحديثات. حاول لاحقاً.')));
    }finally{
      // If the server cannot be contacted, keep the last known maintenance
      // state. An initial failure does not permanently block the directory.
      if(mounted)setState((){
        _checkingUpdate=false;
        _serviceStatusKnown=true;
      });
    }
  }
  Future<void> openAvailableUpdate() async{
    final link=_availableUpdate?.download;
    if(link==null)return;
    try{
      if(!await launchUrl(link,mode:LaunchMode.externalApplication)){
        throw Exception('Unable to open update link');
      }
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('تعذر فتح رابط التحديث. حاول لاحقاً.')));
    }
  }
  void saveFilters(){
    widget.prefs.setString('area',validRegionFilter(area));
  }
  String categoryName(String id)=>_directory.value?.index.category(id)?.name??'خدمات أخرى';
  void toggleFavorite(String id){
    setState((){
      if(!favorites.add(id))favorites.remove(id);
      if(favorites.isEmpty){favoriteSearch.clear();favoriteQuery='';_favoritesVisible=20;}
    });
    widget.prefs.setStringList('favorites', favorites.toList());
  }
  void selectTab(int i){if(i!=tab){
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();setState((){tab=i;_visitedTabs.add(i);});
  }}
  void filterSheet(){
    String a=validRegionFilter(area);
    showModalBottomSheet(context:context,showDragHandle:true,isScrollControlled:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,localSet){
      return SafeArea(child:SingleChildScrollView(child:Padding(
        padding:const EdgeInsets.fromLTRB(20,0,20,20),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('مناطق شمال البصرة',style:Theme.of(ctx).textTheme.titleLarge),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(key:ValueKey(a),value:a,isExpanded:true,
          decoration:const InputDecoration(labelText:'اختيار المنطقة'),
          items:regionOptions.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),
          onChanged:(s)=>localSet(()=>a=validRegionFilter(s))),
        const SizedBox(height:16),
        FilledButton(onPressed:(){setState((){area=a;_homeVisible=20;});saveFilters();Navigator.pop(ctx);},
          child:const Text('عرض النتائج')),
        TextButton(onPressed:()=>localSet(()=>a=allAreas),child:const Text('إعادة ضبط')),
      ]))));
    }));
  }
  Widget regionButton()=>OutlinedButton.icon(onPressed:filterSheet,icon:const Icon(Icons.location_on_outlined),
    label:Text(regionLabel(area),maxLines:1,overflow:TextOverflow.ellipsis));
  void details(Technician t)=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>TechnicianDetail(tech:t,directory:_directory,
    category:categoryName(t.categoryId),isFavorite:()=>favorites.contains(t.id),onFavorite:()=>toggleFavorite(t.id))));
  Widget techCard(Technician t)=>TechnicianCard(key:ValueKey(t.id),tech:t,category:categoryName(t.categoryId),saved:favorites.contains(t.id),
    onFavorite:()=>toggleFavorite(t.id),onDetail:()=>details(t));
  void openCategory(ServiceCategory c){
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.push(context,MaterialPageRoute(builder:(_)=>CategoryPage(category:c,directory:_directory,
      initialArea:area,favorites:favorites,onFavorite:toggleFavorite,
      onFilters:(a){setState((){area=validRegionFilter(a);_homeVisible=20;});saveFilters();})));
  }
  Widget locationPanel({bool compact=false}){
    final dark=isNight(context);
    final primary=accentColor(context);
    final textTheme=Theme.of(context).textTheme;
    final captionStyle=textTheme.bodySmall?.copyWith(color:subtleText(context),
      fontSize:compact?11.5:10.5,height:1.25,fontWeight:FontWeight.w500);
    final regionStyle=textTheme.bodyMedium?.copyWith(
      color:Theme.of(context).colorScheme.onSurface,fontSize:14.5,height:1.3,fontWeight:FontWeight.w700);
    final region=regionLabel(area);
    Widget stackedLabels()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('منطقة الخدمة',style:captionStyle),
      const SizedBox(height:1),
      Text(region,maxLines:compact?2:1,overflow:TextOverflow.ellipsis,style:regionStyle),
    ]);
    // Keep the approved single-line selector when its actual Arabic labels
    // fit. Long districts and accessibility text use a safe two-line layout.
    Widget labels()=>compact?LayoutBuilder(builder:(context,box){
      double widthOf(String text,TextStyle? style){
        final painter=TextPainter(text:TextSpan(text:text,style:style),
          textDirection:Directionality.of(context),
          textScaler:MediaQuery.textScalerOf(context),maxLines:1)..layout();
        final width=painter.width;
        painter.dispose();
        return width;
      }
      final required=widthOf('منطقة الخدمة',captionStyle)+widthOf(region,regionStyle)+19;
      if(required>box.maxWidth)return stackedLabels();
      return Row(children:[
        Text('منطقة الخدمة',style:captionStyle),
        const SizedBox(width:8),
        Container(width:1,height:17,color:primary.withOpacity(.55)),
        const SizedBox(width:8),
        Expanded(child:Text(region,maxLines:1,overflow:TextOverflow.ellipsis,style:regionStyle)),
      ]);
    }):stackedLabels();
    return Material(
      color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(16),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:filterSheet,child:Container(
        decoration:BoxDecoration(
          gradient:LinearGradient(colors:dark
              ?const [Color(0xFF212725),Color(0xFF171B1B)]
              :const [Color(0xFFFFFFFF),Color(0xFFFAF7EF)]),
          borderRadius:BorderRadius.circular(16),border:Border.all(
              color:dark?const Color(0xFF3B3D34):borderColor(context))),
        constraints:const BoxConstraints(minHeight:48),
        padding:EdgeInsets.symmetric(vertical:compact?5:6,horizontal:11),
        child:Row(children:[
          if(compact)SizedBox(width:29,height:29,
            child:Icon(Icons.location_on_outlined,color:primary,size:23))
          else Container(width:34,height:34,
            decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(10)),
            child:Icon(Icons.location_on_outlined,color:primary,size:21)),
          const SizedBox(width:9),
          Expanded(child:labels()),
          if(compact)const SizedBox(width:4),
          Icon(Icons.keyboard_arrow_down_rounded,color:primary,size:23),
        ]),
      )),
    );
  }
  List<ServiceCategory> get homeCategories{
    final selected=categories.where((c)=>c.rank>0).toList()
      ..sort((a,b){final rank=a.rank.compareTo(b.rank);return rank!=0?rank:a.id.compareTo(b.id);});
    return selected.take(11).toList();
  }
  // Approved Home design: compact cards with subtle edges and a gold
  // icon on a softly tinted square. Other service lists stay unchanged.
  Widget _basicServiceTile({required String title,required IconData icon,
    required VoidCallback onTap,bool all=false}){
    final theme=Theme.of(context);
    final dark=isNight(context);
    final accent=accentColor(context);
    final fg=all?theme.colorScheme.onPrimary:theme.colorScheme.onSurface;
    final outline=dark?const Color(0xFF3B3D34):const Color(0xFFE2DCCD);
    final tileColor=dark?const Color(0xFF1C211F):theme.cardColor;
    final iconFill=all?fg.withOpacity(.11):accentWash(context);
    return Material(
      color:all?accent:tileColor,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(DirectoryUi.serviceRadius),
        side:BorderSide(color:all?accent:outline)),
      clipBehavior:Clip.antiAlias,
      child:Tooltip(message:title,child:InkWell(onTap:onTap,child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:5,vertical:3),
        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
          Container(width:DirectoryUi.serviceIcon,height:DirectoryUi.serviceIcon,
            decoration:BoxDecoration(color:iconFill,borderRadius:BorderRadius.circular(9)),
            child:Icon(icon,color:all?fg:accent,size:21)),
          const SizedBox(height:4),
          Text(title,textAlign:TextAlign.center,maxLines:2,
            overflow:TextOverflow.ellipsis,
            style:TextStyle(color:fg,fontWeight:FontWeight.w700,fontSize:DirectoryUi.serviceLabel,height:1.28)),
        ]),
      ))),
    );
  }
  Widget homeServicesSliver(List<ServiceCategory> list)=>SliverLayoutBuilder(builder:(context,box){
    final scaledLabel=MediaQuery.textScalerOf(context).scale(DirectoryUi.serviceLabel);
    final cross=DirectoryUi.gridColumns(box.crossAxisExtent,scaledLabel);
    final count=list.length+1;
    final rows=(count+cross-1)~/cross;
    final available=box.viewportMainAxisExtent-box.precedingScrollExtent-DirectoryUi.homeBottomInset;
    final extent=DirectoryUi.homeGridHeight(availableHeight:available,rows:rows,scaledLabel:scaledLabel);
    return SliverGrid(
      gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:cross,
        crossAxisSpacing:DirectoryUi.homeGap,mainAxisSpacing:DirectoryUi.homeGap,
        mainAxisExtent:extent),
      delegate:SliverChildBuilderDelegate((context,i){
        if(i==list.length)return _basicServiceTile(
          title:'جميع الخدمات',icon:Icons.grid_view_rounded,all:true,
          onTap:(){serviceSearch.clear();setState(()=>serviceQuery='');selectTab(1);});
        final c=list[i];
        return _basicServiceTile(title:c.name,
          icon:iconMap[c.icon]??Icons.home_repair_service_outlined,
          onTap:()=>openCategory(c));
      },childCount:count),
    );
  });
  // Search results retain their existing, more roomy category cards.
  Widget categoriesGrid(List<ServiceCategory> list)=>LayoutBuilder(builder:(context,box){
    final scaledLabel=MediaQuery.textScalerOf(context).scale(DirectoryUi.serviceLabel);
    final cross=DirectoryUi.gridColumns(box.maxWidth,scaledLabel);
    return GridView.builder(
      padding:EdgeInsets.zero,physics:const NeverScrollableScrollPhysics(),shrinkWrap:true,itemCount:list.length,
      gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:cross,
        crossAxisSpacing:DirectoryUi.gap,mainAxisSpacing:DirectoryUi.gap,
        mainAxisExtent:DirectoryUi.searchGridHeight(scaledLabel)),
      itemBuilder:(context,i){
        final c=list[i];
        return Material(
          color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(15),clipBehavior:Clip.antiAlias,
          child:InkWell(onTap:()=>openCategory(c),child:Container(
            padding:const EdgeInsets.symmetric(horizontal:5,vertical:6),
            decoration:BoxDecoration(border:Border.all(color:borderColor(context)),borderRadius:BorderRadius.circular(15)),
            child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              ServiceMark(code:c.icon,size:40),
              const SizedBox(height:6),
              Text(c.name,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:Theme.of(context).colorScheme.onSurface,fontWeight:FontWeight.w700,fontSize:DirectoryUi.serviceLabel,height:1.28)),
            ]),
          )),
        );
      },
    );
  });
  void _clearHomeSearch({bool dismissKeyboard=false}){
    if(dismissKeyboard)FocusManager.instance.primaryFocus?.unfocus();
    search.clear();setState((){query='';_homeVisible=20;});
  }
  void _searchAllAreas(){
    FocusManager.instance.primaryFocus?.unfocus();
    setState((){area=allAreas;_homeVisible=20;});saveFilters();
  }
  Widget homePage(){
    final terms=directorySearchTerms(query);
    final index=_directory.value?.index;
    final matchingCategories=terms.isEmpty||index==null?<ServiceCategory>[]:categories
      .where((c)=>index.matchesCategory(c,terms)).toList();
    final results=terms.isEmpty||index==null?<Technician>[]:index.searchRegion(area,terms);
    // Suggest broadening only when there is a real match in another area.
    // This uses the existing in-memory directory, without another network call.
    final canBroaden=index!=null&&results.isEmpty&&index.hasBroaderMatch(area,terms);
    return RefreshIndicator(onRefresh:load,child:CustomScrollView(
      key:const PageStorageKey<String>('home-directory-list'),
      physics:const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      slivers:[
        SliverPadding(
          padding:const EdgeInsets.fromLTRB(DirectoryUi.pageInset,3,DirectoryUi.pageInset,0),
          sliver:SliverToBoxAdapter(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(demo)const DemoNotice(),
            CachedDirectoryNotice(snapshot:_directory.value),
            if(_availableUpdate!=null&&_dismissedUpdateBuild!=_availableUpdate!.build)...[
              UpdateNotice(info:_availableUpdate!,onUpdate:openAvailableUpdate,
                onDismiss:()=>setState(()=>_dismissedUpdateBuild=_availableUpdate?.build)),
              const SizedBox(height:12),
            ],
            if(ads.any((ad)=>ad.placement=='slider')&&terms.isEmpty)
              AdBento(ads:ads,enabled:tab==0,cached:_adsCached,refreshedAt:_adsAt),
            locationPanel(compact:true),
            const SizedBox(height:6),
            TextField(controller:search,style:const TextStyle(fontSize:DirectoryUi.body),
              textInputAction:TextInputAction.search,
              onSubmitted:(_)=>FocusManager.instance.primaryFocus?.unfocus(),
              onChanged:(s)=>setState((){query=s;_homeVisible=20;}),
              decoration:InputDecoration(hintText:'ابحث عن فني أو خدمة',
                contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:9),
                prefixIconConstraints:const BoxConstraints(minWidth:42,minHeight:44),
                prefixIcon:Icon(Icons.search_rounded,color:subtleText(context)),
                suffixIcon:query.isEmpty?null:IconButton(tooltip:'مسح البحث',
                  onPressed:()=>_clearHomeSearch(),icon:const Icon(Icons.close)))),
            const SizedBox(height:9),
            if(terms.isEmpty)...[
              Text('الخدمات الأساسية',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontSize:19,height:1.3)),
              const SizedBox(height:6),
            ]else...[
              const SectionLabel('نتائج البحث'),const SizedBox(height:12),
            ],
          ])),
        ),
        if(terms.isEmpty)
          SliverPadding(
            padding:const EdgeInsets.fromLTRB(DirectoryUi.pageInset,0,DirectoryUi.pageInset,DirectoryUi.homeBottomInset),
            sliver:homeServicesSliver(homeCategories),
          )
        else
          SliverPadding(
            padding:const EdgeInsets.fromLTRB(DirectoryUi.pageInset,0,DirectoryUi.pageInset,16),
            sliver:SliverList(delegate:SliverChildListDelegate([
              if(matchingCategories.isNotEmpty)...[
                if(results.isNotEmpty)...[
                  Text('الخدمات',style:Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height:7),
                ],
                categoriesGrid(matchingCategories),const SizedBox(height:12),
              ],
              if(results.isNotEmpty)...[
                SectionLabel('الفنيين',trailing:Container(
                  padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),
                  decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(9)),
                  child:Text('${results.length} فني',style:TextStyle(color:accentColor(context),
                    fontWeight:FontWeight.w700,fontSize:12)))),
                const SizedBox(height:8),
                ...results.take(_homeVisible).map(techCard),
              ]else...[
                if(matchingCategories.isEmpty)
                  EmptyState(text:area==allAreas?'لا توجد نتائج مطابقة.':'لا توجد نتائج مطابقة في المنطقة المحددة.')
                else
                  Padding(padding:const EdgeInsets.symmetric(vertical:6),
                    child:Text(area==allAreas?'لا يوجد فنيون مطابقون حالياً.':'لا يوجد فنيون مطابقون في المنطقة المحددة.',
                      textAlign:TextAlign.center,
                      style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context)))),
                if(canBroaden)
                  FilledButton.icon(onPressed:_searchAllAreas,icon:const Icon(Icons.location_on_outlined),
                    label:const Text('البحث في جميع المناطق')),
                if(matchingCategories.isEmpty)
                  TextButton.icon(onPressed:()=>_clearHomeSearch(dismissKeyboard:true),
                    icon:const Icon(Icons.close_rounded),label:const Text('مسح البحث')),
              ],
              if(results.length>_homeVisible)OutlinedButton(onPressed:()=>setState(()=>_homeVisible+=20),
                child:const Text('عرض المزيد')),
            ])),
          ),
      ],
    ));
  }
  Widget serviceRow(ServiceCategory c,int count)=>ListTile(
    contentPadding:const EdgeInsets.symmetric(horizontal:13,vertical:3),
    leading:ServiceMark(code:c.icon,size:40),
    title:Text(c.name,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:DirectoryUi.body)),
    subtitle:Text(count==0?'لا يوجد فنيون حالياً':'$count فني',
      style:TextStyle(color:subtleText(context),fontSize:12)),
    trailing:Icon(Icons.chevron_left_rounded,size:22,color:accentColor(context)),
    onTap:(){FocusManager.instance.primaryFocus?.unfocus();openCategory(c);},
  );
  Widget groupPanel(String key,List<ServiceCategory> items,Map<String,int> counts)=>Container(
    margin:const EdgeInsets.only(bottom:9),decoration:panelDecoration(context,radius:16),clipBehavior:Clip.antiAlias,
    child:ExpansionTile(
      key:PageStorageKey<String>('services-group-$key'),
      tilePadding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
      childrenPadding:const EdgeInsets.only(bottom:3),
      shape:const Border(),collapsedShape:const Border(),
      leading:Container(width:42,height:42,decoration:BoxDecoration(
        color:accentWash(context),borderRadius:BorderRadius.circular(12)),
        child:Icon(groupMarks[key],size:23,color:accentColor(context))),
      title:Text(serviceGroups[key]!,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w700)),
      subtitle:Text('${items.length} خدمات • ${items.fold<int>(0,(sum,c)=>sum+(counts[c.id]??0))} فني',
        style:TextStyle(color:subtleText(context),fontSize:12)),
      iconColor:accentColor(context),collapsedIconColor:subtleText(context),
      children:[
        Divider(height:1,color:borderColor(context)),
        for(var i=0;i<items.length;i++)...[
          if(i>0)Divider(height:1,indent:12,endIndent:12,color:borderColor(context)),
          serviceRow(items[i],counts[items[i].id]??0),
        ],
      ],
    ),
  );
  Widget servicesPage(){
    final terms=directorySearchTerms(serviceQuery);
    final index=_directory.value?.index;
    final matches=index==null?<ServiceCategory>[]:categories.where((c)=>index.matchesCategory(c,terms)).toList();
    // Instant lookup of the counts computed from this directory revision.
    final counts=index?.countsFor(area)??const <String,int>{};
    return RefreshIndicator(onRefresh:load,child:ListView(
      key:const PageStorageKey<String>('all-services-list'),
      keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.fromLTRB(16,3,16,16),children:[
        CachedDirectoryNotice(snapshot:_directory.value),
        locationPanel(),const SizedBox(height:9),
        TextField(controller:serviceSearch,
          style:const TextStyle(fontSize:DirectoryUi.body),
          textInputAction:TextInputAction.search,
          onChanged:(value)=>setState(()=>serviceQuery=value),
          decoration:InputDecoration(hintText:'ابحث عن خدمة',
            contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
            prefixIconConstraints:const BoxConstraints(minWidth:46,minHeight:44),
            prefixIcon:Icon(Icons.search_rounded,color:subtleText(context)),
            suffixIcon:serviceQuery.isEmpty?null:IconButton(tooltip:'مسح البحث',
              onPressed:(){serviceSearch.clear();setState(()=>serviceQuery='');},icon:const Icon(Icons.close)))),
        const SizedBox(height:15),
        SectionLabel(terms.isEmpty?'جميع الخدمات':'نتائج البحث',trailing:Text('${matches.length} قسم',
          style:TextStyle(color:subtleText(context),fontSize:12))),const SizedBox(height:9),
        if(matches.isEmpty)const EmptyState(text:'لا توجد أقسام مطابقة'),
        if(terms.isEmpty)for(final key in serviceGroups.keys)
          if(matches.any((c)=>c.group==key))
            groupPanel(key,matches.where((c)=>c.group==key).toList(),counts),
        if(terms.isNotEmpty&&matches.isNotEmpty)Container(decoration:panelDecoration(context,radius:16),
          clipBehavior:Clip.antiAlias,child:Column(children:[
          for(var i=0;i<matches.length;i++)...[
            if(i>0)Divider(height:1,indent:12,endIndent:12,color:borderColor(context)),
            serviceRow(matches[i],counts[matches[i].id]??0),
          ],
        ])),
      ],
    ));
  }
  void clearFavoriteSearch(){
    favoriteSearch.clear();
    setState((){favoriteQuery='';_favoritesVisible=20;});
  }
  Widget favoritesPage(){
    // SharedPreferences already preserves the order of locally saved IDs.
    // Present newest saved entries first, without erasing unlisted IDs.
    final index=_directory.value?.index;
    final saved=index==null?<Technician>[]:favorites.toList().reversed
      .map((id)=>index.technician(id)).whereType<Technician>().toList();
    final terms=directorySearchTerms(favoriteQuery);
    final results=index==null?<Technician>[]:saved.where((t)=>index.matchesTechnician(t,terms)).toList();
    final hidden=favorites.length-saved.length;
    return RefreshIndicator(onRefresh:load,child:ListView(
      key:const PageStorageKey<String>('favorite-directory-list'),
      physics:const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      padding:const EdgeInsets.fromLTRB(16,3,16,16),children:[
        CachedDirectoryNotice(snapshot:_directory.value),
        if(saved.isNotEmpty)...[
          TextField(controller:favoriteSearch,textInputAction:TextInputAction.search,
            style:const TextStyle(fontSize:DirectoryUi.body),
            onChanged:(value)=>setState((){favoriteQuery=value;_favoritesVisible=20;}),
            decoration:InputDecoration(hintText:'ابحث في المفضلة',
              prefixIcon:Icon(Icons.search_rounded,color:subtleText(context)),
              contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:11),
              suffixIcon:favoriteQuery.isEmpty?null:IconButton(tooltip:'مسح البحث',
                onPressed:clearFavoriteSearch,icon:const Icon(Icons.close_rounded)))),
          const SizedBox(height:14),
          SectionLabel(terms.isEmpty?'الفنيون المحفوظون':'نتائج البحث',
            trailing:Text('${results.length} فني',style:TextStyle(color:subtleText(context),fontSize:12))),
          const SizedBox(height:9),
        ],
        if(favorites.isEmpty)...[
          const EmptyState(text:'لم تحفظ أي فني بعد. اضغط على القلب لحفظ الفني.'),
          FilledButton.icon(onPressed:(){
            clearFavoriteSearch();serviceSearch.clear();
            setState(()=>serviceQuery='');selectTab(1);
          },icon:const Icon(Icons.grid_view_rounded),label:const Text('تصفح الخدمات')),
        ]else if(saved.isEmpty)...[
          const EmptyState(text:'لا يظهر الفنيون المحفوظون في الدليل حالياً. لم تُحذف مفضلتك.'),
          OutlinedButton.icon(onPressed:_refreshingDirectory?null:load,
            icon:const Icon(Icons.refresh_rounded),label:const Text('تحديث البيانات')),
        ]else...[
          if(results.isEmpty)...[
            const EmptyState(text:'لا توجد نتائج مطابقة في المفضلة.'),
            TextButton(onPressed:clearFavoriteSearch,child:const Text('مسح البحث')),
          ],
          ...results.take(_favoritesVisible).map(techCard),
          if(results.length>_favoritesVisible)OutlinedButton(
            onPressed:()=>setState(()=>_favoritesVisible+=20),child:const Text('عرض المزيد')),
          if(hidden>0)Padding(padding:const EdgeInsets.only(top:6),child:Text(
            '$hidden من الفنيين المحفوظين لا يظهرون في الدليل حالياً. لم تُحذف مفضلتك.',
            textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context)))),
        ],
      ],
    ));
  }
  Widget techniciansHubPage()=>ListView(
    key:const PageStorageKey<String>('technicians-hub'),
    padding:const EdgeInsets.fromLTRB(16,6,16,20),children:[
      const JoinTechnicianCard(),
      const SizedBox(height:16),
      SettingsSection(title:'طلبات الفنيين',children:[
        const ApplicationTrackingCard(),
        SettingsRow(icon:Icons.edit_note_rounded,title:'إدارة ملف الفني',
          subtitle:'تعديل البيانات ومعرض الأعمال',
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const ApplicationTrackingPage(manage:true)))),
      ]),
    ],
  );
  Widget settingsPage()=>ListView(
    key:const PageStorageKey<String>('compact-settings'),
    padding:const EdgeInsets.fromLTRB(16,3,16,18),children:[
      SettingsSection(title:'تفضيلات التطبيق',children:[
        SettingsAppearance(mode:widget.mode,onMode:widget.onMode),
        SettingsRow(icon:Icons.location_on_outlined,title:'المنطقة',
          value:regionLabel(area),onTap:_maintenanceMode?null:filterSheet),
        SettingsRow(icon:Icons.refresh_rounded,title:'تحديث البيانات',
          subtitle:_directory.value?.updatedAt==null?'لم يتم حفظ بيانات بعد':
            'آخر تحديث: ${cachedDate(context,_directory.value!.updatedAt!)}',
          trailing:_refreshingDirectory?const SettingsProgress():null,
          onTap:_refreshingDirectory?null:load),
      ]),
      const SizedBox(height:14),
      SettingsSection(title:'عام',children:[
        SettingsRow(icon:Icons.system_update_alt_rounded,
          title:'التحقق من التحديثات',
          subtitle:_availableUpdate==null?null:'الإصدار الجديد ${_availableUpdate!.version}',
          onTap:openUpdatesPage),
        SettingsRow(icon:Icons.privacy_tip_outlined,title:'الخصوصية والتشخيص',
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const PrivacySettingsPage()))),
        SettingsRow(icon:Icons.description_outlined,title:'شروط الاستخدام',
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const PolicyPage(privacy:false)))),
        const ShareAppCard(),
        SettingsRow(icon:Icons.info_outline_rounded,title:'عن خدماتك',
          onTap:()=>showAboutDialog(context:context,applicationName:'خدماتك | KHIDMATAK',
            applicationVersion:appVersion,applicationIcon:const BrandMark(size:46),
            children:const [Text('دليل للتواصل المباشر مع الفنيين في شمال البصرة.')])),
        SettingsRow(icon:Icons.code_rounded,title:'مطور التطبيق',
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const DeveloperProfilePage()))),
      ]),
    ],
  );
  // The Home header is left-to-right for the English brand; the Arabic
  // content, navigation and all other app bars retain their RTL layout.
  PreferredSizeWidget _directoryAppBar(){
    final bar=AppBar(centerTitle:tab!=0,title:tab==0?const Brand():Text(CircleNav.labels[tab],maxLines:1,overflow:TextOverflow.ellipsis),actions:[
      ValueListenableBuilder<NoticeInbox>(valueListenable:_noticeInbox,builder:(context,state,_)=>
        IconButton(tooltip:state.unread>0?'الإشعارات: ${state.unread} جديدة':'الإشعارات',
          onPressed:openNotices,icon:Stack(clipBehavior:Clip.none,children:[
            const Icon(Icons.notifications_none_rounded,size:25),
            if(state.unread>0)PositionedDirectional(end:-8,top:-6,child:Container(
              constraints:const BoxConstraints(minWidth:17,minHeight:17),
              padding:const EdgeInsets.symmetric(horizontal:3,vertical:1),
              decoration:BoxDecoration(color:accentColor(context),borderRadius:BorderRadius.circular(9)),
              child:Text(state.unread>99?'99+':'${state.unread}',textAlign:TextAlign.center,
                style:TextStyle(color:Theme.of(context).colorScheme.onPrimary,fontSize:10,fontWeight:FontWeight.w800)),
            )),
          ]))),
      if(tab==0) Padding(padding:const EdgeInsetsDirectional.only(end:9),child:IconButton(
        tooltip:'تحديث البيانات',onPressed:_refreshingDirectory?null:load,icon:_refreshingDirectory?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh_rounded))),
    ]);
    if(tab!=0)return bar;
    return PreferredSize(preferredSize:bar.preferredSize,
      child:Directionality(textDirection:TextDirection.ltr,child:bar));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:_directoryAppBar(),
    // Preferences and technician entry points remain available when the
    // public directory is unavailable; all existing server checks still apply.
    body:DirectoryContent(child:tab==4&&(_maintenanceMode||!_serviceStatusKnown||loading||error!=null)?settingsPage()
      :tab==2&&(_maintenanceMode||!_serviceStatusKnown||loading||error!=null)?techniciansHubPage()
      :_maintenanceMode?MaintenancePage(
        message:_maintenanceMessage,checking:_checkingUpdate,
        onRetry:()=>checkForUpdate(maintenanceRetry:true),onSettings:()=>selectTab(4),
      )
      :loading||!_serviceStatusKnown?Center(child:SingleChildScrollView(
        padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
          const CircularProgressIndicator(),const SizedBox(height:14),
          const Text('جارٍ تحميل الخدمات',textAlign:TextAlign.center),
          if(_slowDirectory)...[
            const SizedBox(height:6),
            Text('الاتصال بطيء، نحاول تحميل الدليل. يمكنك فتح الإعدادات أثناء الانتظار.',
              textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ],
        ]))):error!=null?Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.cloud_off_rounded,size:42),const SizedBox(height:12),
      const Text('تعذر الاتصال بقاعدة البيانات',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const SizedBox(height:6),
      const Text('لا توجد بيانات محفوظة حديثاً. اتصل بالإنترنت لتحميل الدليل.',textAlign:TextAlign.center),
      const SizedBox(height:12),
      Container(width:double.infinity,padding:const EdgeInsets.all(12),
        decoration:BoxDecoration(color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(12)),
        child:SelectableText(error!,textDirection:TextDirection.ltr,textAlign:TextAlign.left,style:const TextStyle(fontSize:13))),
      const SizedBox(height:12),
      FilledButton(onPressed:load,child:const Text('إعادة المحاولة')),
      TextButton.icon(icon:const Icon(Icons.copy_rounded),label:const Text('نسخ تفاصيل الخطأ'),
        onPressed:() async {await Clipboard.setData(ClipboardData(text:error!));
          if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ الخطأ')));}),
      const SizedBox(height:8),const Text('الإصدار $appVersion',textAlign:TextAlign.center),
    ]))):IndexedStack(index:tab,children:[
      for(var i=0;i<5;i++)TickerMode(enabled:i==tab,child:
        _visitedTabs.contains(i)||i==tab
          ?(i==0?homePage():i==1?servicesPage():i==2?techniciansHubPage():i==3?favoritesPage():settingsPage())
          :const SizedBox.shrink()),
    ])),
    bottomNavigationBar:SafeArea(top:false,child:Padding(
      padding:const EdgeInsets.fromLTRB(12,4,12,6),
      child:DirectoryContent(maxWidth:DirectoryUi.navWidth,child:CircleNav(index:tab,onSelect:selectTab)))),
  );
}

class NoticeCenter extends StatelessWidget {
  final ValueNotifier<NoticeInbox> inbox;
  final Future<void> Function() onRefresh;
  final ValueChanged<Iterable<String>> onRead;
  final ValueChanged<AppNotice> onAction;
  final ValueNotifier<PushDiagnostics> pushDiagnostics;
  final Future<void> Function() onPushCheck;
  const NoticeCenter({super.key,required this.inbox,required this.onRefresh,
    required this.onRead,required this.onAction,required this.pushDiagnostics,
    required this.onPushCheck});
  void openPushCheck(BuildContext context){
    unawaited(onPushCheck());
    showDialog<void>(context:context,builder:(ctx)=>ValueListenableBuilder<PushDiagnostics>(
      valueListenable:pushDiagnostics,builder:(context,state,_)=>AlertDialog(
        title:const Text('فحص الإشعارات'),
        content:SingleChildScrollView(child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
            Text('الإصدار $appVersion',style:Theme.of(context).textTheme.bodySmall),
            if(state.busy)const Padding(padding:EdgeInsets.symmetric(vertical:10),
              child:LinearProgressIndicator()),
            for(final item in <(String,String)>[
              ('Firebase',state.firebase),('إذن الهاتف',state.permission),
              ('رمز الجهاز',state.token),('Supabase',state.server),
              ('القناة العامة',state.topic),
            ])Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(item.$1,style:Theme.of(context).textTheme.titleSmall),
                const SizedBox(height:2),
                Text(item.$2,style:Theme.of(context).textTheme.bodyMedium),
              ])),
            const SizedBox(height:6),
            Text('لا يعرض الفحص رمز الجهاز. نجاح التسجيل لا يعني وصول الإشعار قبل اختبار الإرسال.',
              style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ],
        )),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق')),
          FilledButton(onPressed:state.busy?null:()=>unawaited(onPushCheck()),
            child:const Text('إعادة الفحص')),
        ],
      ),
    ));
  }
  void openNotice(BuildContext context,AppNotice notice){
    onRead([notice.id]);
    showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(notice.title),
      content:SingleChildScrollView(child:Text(notice.message,style:Theme.of(ctx).textTheme.bodyMedium?.copyWith(height:1.75))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق')),
        if(notice.kind=='update'||notice.kind=='application')
          FilledButton(onPressed:(){Navigator.pop(ctx);onAction(notice);},
            child:Text(notice.kind=='update'?'عرض التحديث':'متابعة الطلب')),
      ],
    ));
  }
  @override Widget build(BuildContext context)=>ValueListenableBuilder<NoticeInbox>(
    valueListenable:inbox,builder:(context,state,_)=>Scaffold(
      appBar:AppBar(title:const Text('الإشعارات'),actions:[
        IconButton(tooltip:'تحديث الإشعارات',onPressed:state.loading?null:onRefresh,icon:const Icon(Icons.refresh_rounded)),
      ]),
      body:RefreshIndicator(onRefresh:onRefresh,child:ListView(
        physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
          OutlinedButton.icon(onPressed:()=>openPushCheck(context),
            icon:const Icon(Icons.sync_rounded),label:const Text('فحص الإشعارات')),
          const SizedBox(height:12),
          Row(children:[
            Expanded(child:Text(state.unread==0?'آخر الإشعارات':'${state.unread} إشعار جديد',
              style:Theme.of(context).textTheme.titleMedium)),
            if(state.unread>0)TextButton(onPressed:()=>onRead(state.items.map((n)=>n.id)),
              child:const Text('قراءة الكل')),
          ]),
          if(state.loading)const Padding(padding:EdgeInsets.only(bottom:12),child:LinearProgressIndicator()),
          if(state.failed)...[
            Container(padding:const EdgeInsets.all(12),decoration:panelDecoration(context),child:Row(children:[
              Icon(Icons.cloud_off_outlined,color:subtleText(context)),const SizedBox(width:8),
              Expanded(child:Text(state.items.isEmpty?'تعذر تحميل الإشعارات. اسحب للتحديث.':'تعذر تحديث بعض الإشعارات. يتم عرض النتائج المتاحة.',
                style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context)))),
            ])),const SizedBox(height:12),
          ],
          if(!state.loading&&!state.failed&&state.items.isEmpty)const EmptyState(text:'لا توجد إشعارات حالياً.'),
          for(final item in state.items)...[
            NoticeCard(notice:item,isNew:!state.readIds.contains(item.id),onTap:()=>openNotice(context,item)),
            const SizedBox(height:10),
          ],
        ],
      )),
    ),
  );
}
class NoticeCard extends StatelessWidget {
  final AppNotice notice;
  final bool isNew;
  final VoidCallback onTap;
  const NoticeCard({super.key,required this.notice,required this.isNew,required this.onTap});
  @override Widget build(BuildContext context)=>Material(
    color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(18),
    clipBehavior:Clip.antiAlias,child:InkWell(onTap:onTap,child:Container(
      padding:const EdgeInsets.all(14),decoration:BoxDecoration(
        border:Border.all(color:isNew?accentColor(context).withOpacity(.65):borderColor(context)),
        borderRadius:BorderRadius.circular(18)),
      child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:49,height:49,decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(14)),
          child:Icon(notice.icon,color:accentColor(context),size:24)),
        const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:8,runSpacing:4,children:[
            Text(notice.label,style:TextStyle(color:accentColor(context),fontSize:12,fontWeight:FontWeight.w700)),
            if(isNew)Text('جديد',style:TextStyle(color:accentColor(context),fontSize:12,fontWeight:FontWeight.w700)),
            if(notice.createdAt!=null)Text(MaterialLocalizations.of(context).formatCompactDate(notice.createdAt!),
              style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ]),const SizedBox(height:5),
          Text(notice.title,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:6),
          Text(notice.message,maxLines:3,overflow:TextOverflow.ellipsis,
            style:Theme.of(context).textTheme.bodyMedium?.copyWith(height:1.5,color:subtleText(context))),
        ])),
        const SizedBox(width:5),Icon(Icons.chevron_left_rounded,size:19,color:subtleText(context)),
      ]),
    )),
  );
}

class MaintenancePage extends StatelessWidget {
  final String message;
  final bool checking;
  final VoidCallback onRetry,onSettings;
  const MaintenancePage({super.key,required this.message,required this.checking,
    required this.onRetry,required this.onSettings});
  @override Widget build(BuildContext context)=>Center(
    child:SingleChildScrollView(
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:24),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),
        child:Container(
          padding:const EdgeInsets.all(24),
          decoration:panelDecoration(context,radius:28),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Center(child:Container(
              width:84,height:84,
              decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(26)),
              child:Icon(Icons.construction_rounded,size:40,color:accentColor(context)),
            )),
            const SizedBox(height:20),
            Text('التطبيق تحت الصيانة',textAlign:TextAlign.center,
              style:Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height:10),
            Text(message.trim().isEmpty
                ?'نعمل على تحسين خدماتك. نعتذر عن الإزعاج، يرجى المحاولة لاحقاً.'
                :message,
              textAlign:TextAlign.center,
              style:Theme.of(context).textTheme.bodyMedium?.copyWith(height:1.75,color:subtleText(context))),
            const SizedBox(height:24),
            FilledButton.icon(
              onPressed:checking?null:onRetry,
              icon:checking?const SizedBox(width:18,height:18,
                child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh_rounded),
              label:Text(checking?'جارٍ التحقق...':'التحقق مجدداً'),
            ),
            const SizedBox(height:8),
            OutlinedButton.icon(onPressed:onSettings,icon:const Icon(Icons.settings_outlined),
              label:const Text('الإعدادات')),
            const SizedBox(height:20),
            const Center(child:BrandWordmark(fontSize:15)),
          ]),
        ),
      ),
    ),
  );
}

// Opening wa.me prepares the text for the technician to review and send.
// The app never sends a message or publishes a technician automatically.
// Technician enrollment remains separate from the public directory.
// Only an authorized review can publish a technician.
class JoinTechnicianCard extends StatelessWidget {
  const JoinTechnicianCard({super.key});
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return Container(
      padding:const EdgeInsets.all(16),decoration:panelDecoration(context,radius:20),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Container(width:54,height:54,decoration:BoxDecoration(
            color:accentWash(context),borderRadius:BorderRadius.circular(15)),
            child:Icon(Icons.person_add_alt_1_rounded,size:29,color:accentColor(context))),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('انضم إلى خدماتك',style:theme.textTheme.titleLarge),
            const SizedBox(height:4),
            Text('اعرض خدماتك بعد مراجعة الإدارة.',
              style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ])),
        ]),
        const SizedBox(height:16),
        FilledButton.icon(
          onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const TechnicianApplicationPage())),
          icon:const Icon(Icons.person_add_alt_1_rounded),
          label:const Text('انضم كفني')),
      ]),
    );
  }
}

// A random 128-bit tracking capability. It is not a public request number.
// The raw code stays on the device; Supabase retains only a SHA-256 digest.
String createApplicationTrackingCode(){
  final random=Random.secure();
  return List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
}
String? normalizeApplicationTrackingCode(String value){
  final code=value.trim().toLowerCase().replaceAll(RegExp(r'[\s-]'),'');
  return RegExp(r'^[0-9a-f]{32}$').hasMatch(code)?code:null;
}
String displayApplicationTrackingCode(String code)=>
  [for(var i=0;i<32;i+=8)code.substring(i,i+8)].join('-');

class ApplicationTrackingStore{
  static const key='kh_application_tracking_codes_v1';
  static final ValueNotifier<int> changes=ValueNotifier(0);
  static List<String> fromPrefs(SharedPreferences prefs){
    final list=prefs.getStringList(key)??const <String>[];
    return list.map(normalizeApplicationTrackingCode).whereType<String>().toSet().take(10).toList();
  }
  static Future<List<String>> saved() async =>
    fromPrefs(await SharedPreferences.getInstance());
  static Future<bool> remember(String code) async{
    final normalized=normalizeApplicationTrackingCode(code);
    if(normalized==null)return false;
    final prefs=await SharedPreferences.getInstance();
    final old=fromPrefs(prefs);
    final saved=await prefs.setStringList(key,[normalized,...old.where((v)=>v!=normalized)].take(10).toList());
    if(saved&&!old.contains(normalized))changes.value++;
    return saved;
  }
  static Future<bool> forget(String code) async{
    final prefs=await SharedPreferences.getInstance();
    final old=fromPrefs(prefs);
    final saved=await prefs.setStringList(key,old.where((v)=>v!=code).toList());
    if(saved&&old.contains(code))changes.value++;
    return saved;
  }
}

class ApplicationTrackingResult{
  final String status,reason;
  final DateTime? created,reviewed;
  final bool published;
  const ApplicationTrackingResult(this.status,this.reason,this.created,this.reviewed,this.published);
  factory ApplicationTrackingResult.parse(dynamic raw){
    if(raw is! Map)throw const FormatException('invalid response');
    final status=raw['status'];
    if(status is! String||!['pending','approved','rejected','not_found'].contains(status)){
      throw const FormatException('invalid status');
    }
    DateTime? parseDate(dynamic value)=>value is String?DateTime.tryParse(value)?.toLocal():null;
    final reason=status=='rejected'&&raw['rejection_reason'] is String?raw['rejection_reason'] as String:'';
    return ApplicationTrackingResult(status,reason,parseDate(raw['created_at']),parseDate(raw['reviewed_at']),
      status=='approved'&&raw['published']==true);
  }
}

// Private, device-local decision history. A random local ID is independent
// of the secret tracking code and is safe to keep in notice_read_ids.
// Cache only the status, publication flag and dates, never names or details.
class ApplicationDecisionNotice{
  final String localId,status;
  final DateTime? reviewed;
  final DateTime date;
  final bool published;
  const ApplicationDecisionNotice(this.localId,this.status,this.reviewed,this.date,this.published);
  factory ApplicationDecisionNotice.fromResult(ApplicationTrackingResult result,ApplicationDecisionNotice? prior){
    final same=prior!=null&&prior.status==result.status&&prior.reviewed==result.reviewed;
    return ApplicationDecisionNotice(same?prior!.localId:createApplicationTrackingCode(),
      result.status,result.reviewed,result.reviewed??result.created??(same?prior!.date:DateTime.now()),result.published);
  }
  static ApplicationDecisionNotice? fromLocal(dynamic raw){
    if(raw is! Map)return null;
    final id=raw['id'],status=raw['status'];
    if(id is! String||normalizeApplicationTrackingCode(id)!=id||
      (status!='approved'&&status!='rejected'))return null;
    final date=DateTime.tryParse(raw['date']?.toString()??'')?.toLocal();
    if(date==null)return null;
    return ApplicationDecisionNotice(id,status as String,
      DateTime.tryParse(raw['reviewed']?.toString()??'')?.toLocal(),date,
      raw['published']==true);
  }
  Map<String,dynamic> toLocal()=>{'id':localId,'status':status,
    'reviewed':reviewed?.toUtc().toIso8601String(),'date':date.toUtc().toIso8601String(),'published':published};
  AppNotice toNotice(String ownerCode)=>AppNotice(id:'application:$localId',kind:'application',
    title:status=='approved'?'تم قبول طلب الانضمام':'تمت مراجعة طلب الانضمام',
    message:status=='approved'?(published?'تم قبول طلبك ونشر ملفك في دليل خدماتك.':
      'تمت الموافقة على طلبك. افتح المتابعة للتحقق من حالة النشر.'):
      'لم تتم الموافقة على طلبك. افتح المتابعة للاطلاع على التفاصيل.',
    createdAt:date,trackingCode:ownerCode);
}

class ApplicationTrackingCard extends StatelessWidget{
  const ApplicationTrackingCard({super.key});
  @override Widget build(BuildContext context)=>SettingsRow(
    icon:Icons.track_changes_rounded,title:'متابعة طلب الانضمام',
    subtitle:'تحقق من حالة الطلب',
    onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_)=>const ApplicationTrackingPage())),
  );
}

class ApplicationTrackingCodeCard extends StatelessWidget{
  final String code;
  const ApplicationTrackingCodeCard({super.key,required this.code});
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(16),decoration:panelDecoration(context,radius:18),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('رمز المتابعة الخاص بك',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:12),
      SelectableText(displayApplicationTrackingCode(code),
        textDirection:TextDirection.ltr,textAlign:TextAlign.center,
        style:Theme.of(context).textTheme.bodyLarge?.copyWith(fontFamily:'monospace',fontWeight:FontWeight.w700,
          color:accentColor(context),height:1.55)),
      const SizedBox(height:12),
      OutlinedButton.icon(
        onPressed:() async{
          try{
            await Clipboard.setData(ClipboardData(text:displayApplicationTrackingCode(code)));
            if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ رمز المتابعة')));
          }catch(_){
            if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر النسخ. يمكنك تحديد الرمز ونسخه يدوياً.')));
          }
        },
        icon:const Icon(Icons.copy_rounded),label:const Text('نسخ الرمز')),
      const SizedBox(height:6),
      Text('احتفظ بنسخة خاصة من الرمز لاستعماله عند تغيير الهاتف. لا تشاركه مع الآخرين.',
        textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
    ]),
  );
}

class ApplicationTrackingPage extends StatefulWidget{
  final String? initialCode;
  final bool manage;
  const ApplicationTrackingPage({super.key,this.initialCode,this.manage=false});
  @override State<ApplicationTrackingPage> createState()=>_ApplicationTrackingPageState();
}
class _ApplicationTrackingPageState extends State<ApplicationTrackingPage>{
  final controller=TextEditingController();
  List<String> savedCodes=[];
  String? error,saveNotice,checkedCode;
  ApplicationTrackingResult? result;
  bool loadingSaved=true,checking=false,forgetting=false;
  bool get busy=>loadingSaved||checking||forgetting;
  @override void initState(){super.initState();loadSaved();}
  @override void dispose(){controller.dispose();super.dispose();}
  Future<void> loadSaved() async{
    List<String> list=[];
    try{list=await ApplicationTrackingStore.saved();}catch(_){}
    if(!mounted)return;
    final first=normalizeApplicationTrackingCode(widget.initialCode??'')??(list.isEmpty?null:list.first);
    setState((){
      savedCodes=list;
      if(first!=null)controller.text=displayApplicationTrackingCode(first);
      loadingSaved=false;
    });
    if(first!=null)await check();
  }
  Future<void> check() async{
    if(busy)return;
    FocusScope.of(context).unfocus();
    final code=normalizeApplicationTrackingCode(controller.text);
    if(code==null){setState((){result=null;checkedCode=null;error='أدخل رمز المتابعة الكامل المكون من 32 حرفاً ورقماً.';saveNotice=null;});return;}
    setState((){checking=true;error=null;saveNotice=null;result=null;checkedCode=null;});
    try{
      if(!Directory.configured)throw Exception();
      // POST keeps the secret capability out of URLs and URL histories.
      final response=await http.post(Directory.endpoint('rpc/khidmatak_application_tracking'),
        headers:Directory.headers,body:jsonEncode({'p_tracking_code':code})).timeout(const Duration(seconds:20));
      if(!mounted)return;
      if(response.statusCode<200||response.statusCode>=300){
        Map<String,dynamic> body={};
        try{body=Map<String,dynamic>.from(jsonDecode(response.body) as Map);}catch(_){}
        setState(()=>error=response.statusCode==429||response.statusCode==420?'محاولات كثيرة. انتظر دقيقة ثم حاول مجدداً.':body['code']=='PGRST202'||body['code']=='42883'
          ?'ميزة متابعة الطلب غير متاحة حالياً. يرجى التواصل مع الإدارة.'
          :'تعذر الاستعلام عن الطلب. حاول مجدداً.');
        return;
      }
      final entry=ApplicationTrackingResult.parse(jsonDecode(response.body));
      if(entry.status!='not_found'){
        bool remembered=false;
        try{
          remembered=await ApplicationTrackingStore.remember(code);
          if(remembered){
            final saved=await ApplicationTrackingStore.saved();
            if(mounted)setState(()=>savedCodes=saved);
          }
        }catch(_){}
        if(!mounted)return;
        if(!remembered)saveNotice='لم يُحفظ الرمز على الهاتف. انسخه للاحتفاظ به.';
      }
      if(!mounted)return;
      setState((){result=entry;checkedCode=code;controller.text=displayApplicationTrackingCode(code);});
    }catch(_){
      if(mounted)setState(()=>error='تعذر الاتصال بالخادم. تحقق من الإنترنت واضغط تحديث الحالة.');
    }finally{if(mounted)setState(()=>checking=false);}
  }
  Future<void> forgetCode(String code) async{
    if(busy||!savedCodes.contains(code))return;
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('إزالة الرمز المحفوظ؟'),
      content:const Text('سيُزال الرمز من هذا الهاتف فقط ولن يُلغى الطلب. تأكد من حفظ نسخة منه.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('إزالة')),
      ],
    ));
    if(confirm!=true||!mounted)return;
    setState(()=>forgetting=true);
    try{
      if(!await ApplicationTrackingStore.forget(code))throw Exception();
      final updated=await ApplicationTrackingStore.saved();
      if(!mounted)return;
      setState((){
        savedCodes=updated;controller.clear();result=null;checkedCode=null;error=null;saveNotice=null;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تمت إزالة الرمز من هذا الهاتف')));
    }catch(_){
      if(mounted)setState(()=>error='تعذر إزالة الرمز. حاول مجدداً.');
    }finally{if(mounted)setState(()=>forgetting=false);}
  }
  void setCode(String next){
    if(busy)return;
    setState((){
      controller.text=displayApplicationTrackingCode(next);
      result=null;checkedCode=null;error=null;saveNotice=null;
    });
    check();
  }
  Widget statusPanel(ApplicationTrackingResult data){
    final theme=Theme.of(context);
    final dark=isNight(context);
    final color=data.status=='approved'?(dark?const Color(0xFF91D8B1):const Color(0xFF236844)):
      data.status=='rejected'?theme.colorScheme.error:accentColor(context);
    final icon=data.status=='approved'?Icons.check_circle_outline_rounded:
      data.status=='rejected'?Icons.cancel_outlined:
      data.status=='not_found'?Icons.search_off_rounded:Icons.hourglass_top_rounded;
    final title=data.status=='approved'?(data.published?'تم القبول والنشر':'تم قبول الطلب'):
      data.status=='rejected'?'تم رفض الطلب':data.status=='not_found'?'لم نعثر على الطلب':'قيد المراجعة';
    final subtitle=data.status=='approved'?(data.published?'ملفك متاح الآن في دليل خدماتك.':'تمت الموافقة سابقاً؛ الملف غير معروض حالياً. تواصل مع الإدارة عند الحاجة.'):
      data.status=='rejected'?'راجعت الإدارة طلبك ولم توافق عليه.':
      data.status=='not_found'?'تأكد من كتابة الرمز كاملاً. إذا لم يكن إرسال الطلب مؤكداً، حاول مجدداً بعد التحقق من الاتصال.':
      'وصل طلبك إلى الإدارة وننتظر نتيجة المراجعة.';
    final fmt=MaterialLocalizations.of(context);
    return Container(padding:const EdgeInsets.all(18),decoration:panelDecoration(context,radius:20),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Center(child:Container(width:76,height:76,decoration:BoxDecoration(color:color.withOpacity(.13),shape:BoxShape.circle),
          child:Icon(icon,color:color,size:40))),
        const SizedBox(height:14),
        Text(title,textAlign:TextAlign.center,style:theme.textTheme.titleLarge?.copyWith(color:color)),
        const SizedBox(height:8),
        Text(subtitle,textAlign:TextAlign.center,style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
        if(data.status=='rejected')...[
          const SizedBox(height:16),
          Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:color.withOpacity(.08),borderRadius:BorderRadius.circular(13)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('سبب الرفض',style:theme.textTheme.titleMedium?.copyWith(color:color)),
              const SizedBox(height:6),
              SelectableText(data.reason.trim().isEmpty?'لم يُذكر سبب. تواصل مع الإدارة.':data.reason),
            ])),
        ],
        if(data.created!=null||data.reviewed!=null)...[
          const SizedBox(height:16),const Divider(),
          if(data.created!=null)ListTile(contentPadding:EdgeInsets.zero,dense:true,
            leading:Icon(Icons.calendar_today_outlined,color:accentColor(context),size:20),
            title:const Text('تاريخ إرسال الطلب'),trailing:Text(fmt.formatMediumDate(data.created!))),
          if(data.reviewed!=null)ListTile(contentPadding:EdgeInsets.zero,dense:true,
            leading:Icon(Icons.event_available_outlined,color:accentColor(context),size:20),
            title:const Text('تاريخ المراجعة'),trailing:Text(fmt.formatMediumDate(data.reviewed!))),
        ],
      ]),
    );
  }
  @override Widget build(BuildContext context){
    final code=normalizeApplicationTrackingCode(controller.text);
    final theme=Theme.of(context);
    return Scaffold(appBar:AppBar(title:Text(widget.manage?'إدارة ملف الفني':'متابعة الطلب')),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(16),decoration:panelDecoration(context,radius:20),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text('رمز المتابعة',style:theme.textTheme.titleMedium),
            const SizedBox(height:6),
            Text(widget.manage?'أدخل رمز متابعة طلبك المقبول لإدارة الملف.':'أدخل الرمز الذي حصلت عليه بعد إرسال طلب الانضمام.',style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
            const SizedBox(height:14),
            if(loadingSaved)const LinearProgressIndicator(),
            if(savedCodes.length>1)...[
              DropdownButtonFormField<String>(
                key:ValueKey(code),value:code!=null&&savedCodes.contains(code)?code:null,isExpanded:true,
                decoration:const InputDecoration(labelText:'الرموز المحفوظة'),
                items:savedCodes.map((v)=>DropdownMenuItem(value:v,child:Text('…${v.substring(24).toUpperCase()}',textDirection:TextDirection.ltr))).toList(),
                onChanged:busy?null:(v){if(v!=null)setCode(v);},
              ),
              const SizedBox(height:12),
            ],
            TextField(controller:controller,enabled:!busy,textDirection:TextDirection.ltr,
              autocorrect:false,enableSuggestions:false,maxLength:80,
              decoration:const InputDecoration(labelText:'الرمز الكامل',hintText:'XXXX…',counterText:''),
              onChanged:(_)=>setState((){result=null;checkedCode=null;error=null;saveNotice=null;}),
              onSubmitted:(_)=>check()),
            const SizedBox(height:12),
            FilledButton.icon(onPressed:busy?null:check,
              icon:checking?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):
                const Icon(Icons.refresh_rounded),
              label:Text(checking?'جارٍ التحقق…':widget.manage?'التحقق من الرمز':'تحديث الحالة')),
            if(error!=null)...[
              const SizedBox(height:12),
              Text(error!,textAlign:TextAlign.center,style:TextStyle(color:theme.colorScheme.error)),
            ],
            if(saveNotice!=null)...[
              const SizedBox(height:10),Text(saveNotice!,textAlign:TextAlign.center),
            ],
          ])),
        const SizedBox(height:14),
        if(result!=null&&checkedCode==code)statusPanel(result!),
        if(result?.status=='approved'&&checkedCode==code&&code!=null)...[
          const SizedBox(height:12),FilledButton.icon(onPressed:busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>TechnicianProfileChangePage(trackingCode:code))),icon:const Icon(Icons.edit_note_rounded),label:const Text('إدارة ملف الفني')),
        ],
        if(code!=null)...[
          const SizedBox(height:14),ApplicationTrackingCodeCard(code:code),
          if(savedCodes.contains(code))TextButton.icon(
            onPressed:busy?null:()=>forgetCode(code),icon:const Icon(Icons.delete_outline_rounded),
            label:const Text('إزالة الرمز من هذا الهاتف')),
        ],
        TextButton.icon(onPressed:()=>contact(context,adminWhatsApp,true),
          icon:const Icon(Icons.chat_outlined),label:const Text('التواصل مع الإدارة')),
      ])));
  }
}

String? applicationPhone(String value){
  const eastern='٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
  final normalized=value.split('').map((ch){
    final i=eastern.indexOf(ch);
    return i<0?ch:'${i%10}';
  }).join().replaceAll(RegExp(r'[^0-9]'),'');
  if(RegExp(r'^07[0-9]{9}$').hasMatch(normalized))return normalized;
  if(RegExp(r'^9647[0-9]{9}$').hasMatch(normalized))return '0${normalized.substring(3)}';
  if(RegExp(r'^009647[0-9]{9}$').hasMatch(normalized))return '0${normalized.substring(5)}';
  return null;
}

// Re-encode selected photos off the UI isolate; discard EXIF/location metadata.
// Only a single still JPEG frame is sent to the private review queue.
Uint8List compressApplicationPhoto(Map<String,Object> args){
  final bytes=args['bytes'] as Uint8List;
  final avatar=args['avatar'] as bool;
  final decoder=img.findDecoderForData(bytes);
  final info=decoder?.startDecode(bytes);
  if(info==null||info.width<1||info.height<1||info.width*info.height>16000000){
    throw const FormatException('Unsupported image size');
  }
  final decoded=decoder!.decodeFrame(0);
  if(decoded==null)throw const FormatException('Invalid image');
  var resized=img.bakeOrientation(decoded);
  final maxSide=avatar?640:1280;
  if(resized.width>maxSide||resized.height>maxSide){
    resized=resized.width>=resized.height
      ?img.copyResize(resized,width:maxSide)
      :img.copyResize(resized,height:maxSide);
  }
  // Fresh RGB canvas omits embedded camera/location data and flattens alpha.
  var clean=img.Image(width:resized.width,height:resized.height,numChannels:3);
  img.fill(clean,color:img.ColorRgb8(255,255,255));
  img.compositeImage(clean,resized);
  final cap=avatar?130000:280000;
  for(var pass=0;pass<4;pass++){
    for(final quality in [86,76,65,54,44]){
      final result=img.encodeJpg(clean,quality:quality);
      if(result.length<=cap)return result;
    }
    final w=(clean.width*.75).round().clamp(1,1280).toInt();
    final h=(clean.height*.75).round().clamp(1,1280).toInt();
    clean=img.copyResize(clean,width:w,height:h);
  }
  throw const FormatException('Unable to compress photo');
}

class TechnicianApplicationPage extends StatefulWidget {
  const TechnicianApplicationPage({super.key});
  @override State<TechnicianApplicationPage> createState()=>_TechnicianApplicationPageState();
}
class _TechnicianApplicationPageState extends State<TechnicianApplicationPage>{
  final form=GlobalKey<FormState>();
  final name=TextEditingController(), phone=TextEditingController(), whatsapp=TextEditingController();
  final description=TextEditingController(), details=TextEditingController();
  final picker=ImagePicker();
  List<ServiceCategory> choices=[];
  String? categoryId,area;
  Uint8List? avatar;
  final gallery=<Uint8List>[];
  bool loading=true,picking=false,sending=false,consent=false,sameNumber=true,submitted=false;
  String? categoryError,error,trackingCode,trackingPhone;
  bool trackingUnconfirmed=false;
  bool get busy=>picking||sending;
  @override void initState(){super.initState();loadCategories();}
  @override void dispose(){
    for(final c in [name,phone,whatsapp,description,details]){c.dispose();}
    super.dispose();
  }
  Future<void> loadCategories() async{
    setState((){loading=true;categoryError=null;});
    try{
      if(!Directory.configured)throw Exception();
      final rows=await Directory.categoryRows();
      final list=rows.map(ServiceCategory.fromJson).toList();
      if(!mounted)return;
      setState((){
        choices=list;
        if(!choices.any((c)=>c.id==categoryId))categoryId=null;
        if(choices.isEmpty)categoryError='لا توجد أقسام متاحة للتسجيل الآن.';
      });
    }catch(_){if(mounted)setState(()=>categoryError='تعذر تحميل الأقسام. تحقق من الإنترنت وحاول مجدداً.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  void message(String text){
    if(mounted)setState(()=>error=text);
  }
  Future<void> pickPhoto(bool profile) async{
    if(busy||(!profile&&gallery.length>=6))return;
    setState((){picking=true;error=null;});
    try{
      // One photo at a time avoids unbounded multi-image memory use.
      final file=await picker.pickImage(source:ImageSource.gallery,
        maxWidth:profile?1280:1920,maxHeight:profile?1280:1920,imageQuality:92);
      if(file==null||!mounted)return;
      if(await file.length()>8*1024*1024)throw const FormatException('Photo too large');
      final bytes=await file.readAsBytes();
      if(bytes.isEmpty||bytes.length>8*1024*1024)throw const FormatException('Photo size');
      final result=await compute(compressApplicationPhoto,<String,Object>{'bytes':bytes,'avatar':profile});
      if(!mounted)return;
      setState((){if(profile){avatar=result;}else if(gallery.length<6){gallery.add(result);}});
    }catch(_){message('تعذر تجهيز الصورة. اختر صورة JPG أو PNG أو WebP أخرى.');}
    finally{if(mounted)setState(()=>picking=false);}
  }
  Future<void> submit() async{
    if(busy||submitted||loading||categoryError!=null)return;
    FocusScope.of(context).unfocus();
    if(!(form.currentState?.validate()??false))return;
    if(!consent){message('وافق على إرسال بياناتك ونشرها بعد المراجعة.');return;}
    final ph=applicationPhone(phone.text)!;
    final wa=sameNumber?ph:applicationPhone(whatsapp.text)!;
    setState((){sending=true;error=null;});
    bool requestStarted=false;
    try{
      // Persist a new random code BEFORE sending. If the connection drops
      // after commit, the user can still check this same request. Retry with
      // the same code for the same phone so the server handles it once.
      if(trackingCode==null||trackingPhone!=ph){
        trackingCode=createApplicationTrackingCode();
        trackingPhone=ph;
        trackingUnconfirmed=false;
      }
      final code=trackingCode!;
      if(!await ApplicationTrackingStore.remember(code)){
        message('تعذر حفظ رمز المتابعة على هاتفك. حاول مجدداً قبل إرسال الطلب.');return;
      }
      if(!mounted)return;
      requestStarted=true;
      final r=await http.post(Directory.endpoint('rpc/khidmatak_submit_tracked_application'),
        headers:Directory.headers,
        body:jsonEncode({'p_tracking_code':code,'p_application':{
          'name':name.text.trim(),'category_id':categoryId,'area':area,
          'phone':ph,'whatsapp':wa,'description':description.text.trim(),
          'details':details.text.trim(),'consent':true,
          'photo_data':avatar==null?null:base64Encode(avatar!),
          'portfolio_data':gallery.map(base64Encode).toList(),
        }})).timeout(const Duration(seconds:60));
      if(!mounted)return;
      if(r.statusCode>=200&&r.statusCode<300){
        final result=jsonDecode(r.body);
        if(result=='received'){
          setState((){submitted=true;trackingUnconfirmed=false;avatar=null;gallery.clear();consent=false;});
          for(final c in [name,phone,whatsapp,description,details]){c.clear();}
          return;
        }
        if(result=='unavailable'||result=='busy'){
          if(!trackingUnconfirmed)await discardUnsentCode(code);
          if(!mounted)return;
          message(result=='unavailable'?'لا يمكن تسجيل طلب جديد بهذا الرقم حالياً. إذا سبق أن أرسلت طلباً أو لديك ملف، تابع طلبك أو تواصل مع الإدارة.':
            'طلبات الانضمام ممتلئة حالياً. يرجى المحاولة لاحقاً أو التواصل مع الإدارة.');
          return;
        }
      }
      if(r.statusCode==429||r.statusCode==420){
        message('محاولات كثيرة. انتظر دقيقة قبل إعادة إرسال الطلب.');return;
      }
      Map<String,dynamic> response={};
      try{response=Map<String,dynamic>.from(jsonDecode(r.body) as Map);}catch(_){}
      if(response['code']=='PGRST202'||response['code']=='42883'){
        if(!trackingUnconfirmed)await discardUnsentCode(code);
        message('التسجيل الإلكتروني غير متاح حالياً. يمكنك التواصل مع الإدارة.');
      }else if(response['message']=='INVALID_APPLICATION'){
        if(!trackingUnconfirmed)await discardUnsentCode(code);
        message('تحقق من الاسم والأرقام والقسم والمنطقة ثم حاول مجدداً.');
      }else if(response['message']=='INVALID_IMAGE'){
        if(!trackingUnconfirmed)await discardUnsentCode(code);
        message('إحدى الصور غير مناسبة. أزلها واختر صورة أخرى.');
      }else{
        if(mounted)setState(()=>trackingUnconfirmed=true);
        message('تعذر تأكيد وصول الطلب. تحقق من حالة الطلب قبل المحاولة مجدداً.');
      }
    }catch(_){
      if(requestStarted){
        if(mounted)setState(()=>trackingUnconfirmed=true);
        message('لم نستطع تأكيد وصول الطلب. احتفظنا برمز المتابعة؛ تحقق من حالة الطلب ثم حاول مجدداً عند الحاجة.');
      }else{message('تعذر تجهيز رمز المتابعة وحفظه. حاول مجدداً قبل الإرسال.');}
    }finally{if(mounted)setState(()=>sending=false);}
  }
  Future<void> discardUnsentCode(String code) async{
    try{await ApplicationTrackingStore.forget(code);}catch(_){}
    // Definitively refused/invalid submissions need not remain in local history.
    // The form retains this code for a safe retry.
  }
  void openTracking(){
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>ApplicationTrackingPage(initialCode:trackingCode)));
  }
  Widget caption(String text)=>Padding(padding:const EdgeInsets.only(bottom:10),
    child:Text(text,style:Theme.of(context).textTheme.titleMedium));
  Widget section(List<Widget> children)=>Container(
    margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(15),
    decoration:panelDecoration(context,radius:18),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
  Widget input(TextEditingController c,String label,int max,{int lines=1,bool number=false,bool requiredName=false}){
    return Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
      controller:c,enabled:!busy,maxLength:max,maxLines:lines,
      textDirection:number?TextDirection.ltr:TextDirection.rtl,
      keyboardType:number?TextInputType.phone:(lines>1?TextInputType.multiline:TextInputType.name),
      inputFormatters:[if(number)FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹+ ()-]'))],
      decoration:InputDecoration(labelText:label,counterText:lines==1?'':null,
        hintText:number?'0770 000 0000':null),
      validator:(v){
        if(number&&applicationPhone(v??'')==null)return 'أدخل رقم هاتف عراقياً صحيحاً';
        if(requiredName&&(v??'').trim().length<2)return 'أدخل الاسم الكامل';
        return null;
      },
    ));
  }
  Widget thumb(Uint8List bytes,VoidCallback remove)=>Stack(fit:StackFit.expand,children:[
    ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.memory(bytes,fit:BoxFit.cover,cacheWidth:320)),
    Positioned(top:2,left:2,child:Material(color:Colors.black54,shape:const CircleBorder(),
      child:IconButton(tooltip:'إزالة الصورة',onPressed:busy?null:remove,
        icon:const Icon(Icons.close,color:Colors.white,size:18),visualDensity:VisualDensity.compact))),
  ]);
  Widget addTile(VoidCallback action)=>OutlinedButton(
    onPressed:busy?null:action,
    style:OutlinedButton.styleFrom(padding:EdgeInsets.zero,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
    child:const Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(Icons.add_photo_alternate_outlined,size:28),SizedBox(height:4),Text('إضافة',style:TextStyle(fontSize:12)),
    ]));
  Widget support()=>TextButton.icon(
    onPressed:busy?null:()=>contact(context,adminWhatsApp,true),
    icon:const Icon(Icons.chat_outlined),label:const Text('التواصل مع الإدارة'),
  );
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return PopScope(canPop:!busy,child:Scaffold(
      appBar:AppBar(title:const Text('انضم كفني')),
      body:SafeArea(child:submitted?ListView(
        padding:const EdgeInsets.all(24),children:[
          Center(child:Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:accentWash(context),shape:BoxShape.circle),
            child:Icon(Icons.check_circle_outline_rounded,color:accentColor(context),size:58))),
          const SizedBox(height:20),Text('تم إرسال طلبك',textAlign:TextAlign.center,style:theme.textTheme.headlineSmall),
          const SizedBox(height:12),Text('وصل طلبك إلى الإدارة. يمكنك متابعة حالة المراجعة دون إنشاء حساب.',
            textAlign:TextAlign.center,style:theme.textTheme.bodyMedium),
          const SizedBox(height:20),
          if(trackingCode!=null)ApplicationTrackingCodeCard(code:trackingCode!),
          const SizedBox(height:14),
          FilledButton.icon(onPressed:openTracking,icon:const Icon(Icons.track_changes_rounded),label:const Text('متابعة حالة الطلب')),
          OutlinedButton(onPressed:()=>Navigator.pop(context),child:const Text('العودة إلى صفحة الفنيين')),
          support(),
        ]):Form(key:form,child:ListView(padding:const EdgeInsets.all(16),children:[
          Row(children:[
            Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(16)),
              child:Icon(Icons.handyman_outlined,color:accentColor(context),size:30)),
            const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('أضف ملفك المهني',style:theme.textTheme.headlineSmall),
              Text('خدمات شمال البصرة',style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
            ])),
          ]),
          const SizedBox(height:18),
          section([
            caption('الصورة الشخصية (اختياري)'),
            Center(child:SizedBox(width:106,height:106,child:avatar==null?addTile(()=>pickPhoto(true)):
              thumb(avatar!,()=>setState(()=>avatar=null)))),
            const SizedBox(height:10),
            Text('اختر صورة واضحة تملك حق نشرها.',textAlign:TextAlign.center,style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ]),
          section([
            caption('المعلومات الأساسية'),
            input(name,'الاسم الكامل',120,requiredName:true),
            if(loading)const LinearProgressIndicator(),
            if(categoryError!=null)...[
              Text(categoryError!,style:TextStyle(color:theme.colorScheme.error)),
              TextButton.icon(onPressed:busy?null:loadCategories,icon:const Icon(Icons.refresh),label:const Text('إعادة تحميل الأقسام')),
            ],
            DropdownButtonFormField<String>(
              value:categoryId,isExpanded:true,decoration:const InputDecoration(labelText:'اختصاص الفني'),
              items:choices.map((c)=>DropdownMenuItem(value:c.id,child:Text(c.name,overflow:TextOverflow.ellipsis))).toList(),
              onChanged:busy||loading||choices.isEmpty?null:(v)=>setState(()=>categoryId=v),
              validator:(v)=>v==null?'اختر الخدمة':null,
            ),
            const SizedBox(height:12),
            DropdownButtonFormField<String>(
              value:area,isExpanded:true,decoration:const InputDecoration(labelText:'منطقة العمل'),
              items:northBasraAreas.map((a)=>DropdownMenuItem(value:a,child:Text(a))).toList(),
              onChanged:busy?null:(v)=>setState(()=>area=v),
              validator:(v)=>v==null?'اختر المنطقة':null,
            ),
          ]),
          section([
            caption('طرق التواصل'),
            input(phone,'رقم الهاتف',22,number:true),
            SwitchListTile(contentPadding:EdgeInsets.zero,value:sameNumber,
              onChanged:busy?null:(v)=>setState(()=>sameNumber=v),
              title:const Text('واتساب هو نفس رقم الهاتف')),
            if(!sameNumber)input(whatsapp,'رقم واتساب',22,number:true),
          ]),
          section([
            caption('عن خدماتك'),
            input(description,'نبذة عن العمل (اختياري)',500,lines:3),
            input(details,'تفاصيل العمل (اختياري)',2000,lines:4),
          ]),
          section([
            Row(children:[Expanded(child:caption('معرض الأعمال (اختياري)')),Text('${gallery.length}/6',style:theme.textTheme.bodySmall)]),
            GridView.count(crossAxisCount:3,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
              mainAxisSpacing:8,crossAxisSpacing:8,children:[
                for(var i=0;i<gallery.length;i++)thumb(gallery[i],()=>setState(()=>gallery.removeAt(i))),
                if(gallery.length<6)addTile(()=>pickPhoto(false)),
              ]),
            if(picking)...[const SizedBox(height:12),const LinearProgressIndicator()],
            const SizedBox(height:10),
            Text('حتى 6 صور. يتم ضغط الصور قبل إرسالها لتقليل استهلاك الإنترنت.',style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ]),
          section([
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:consent,
              onChanged:busy?null:(v)=>setState(()=>consent=v??false),
              title:const Text('أوافق على إرسال البيانات والصور للإدارة ونشر المعلومات وطرق التواصل المختارة بعد الموافقة.'),
              controlAffinity:ListTileControlAffinity.leading),
            Text('أرسل معلوماتك وصور أعمالك فقط بعد الحصول على الإذن اللازم.',
              style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context))),
          ]),
          if(error!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:Text(error!,
            textAlign:TextAlign.center,style:TextStyle(color:theme.colorScheme.error,fontWeight:FontWeight.w600))),
          FilledButton.icon(onPressed:busy||loading||categoryError!=null?null:submit,
            icon:sending?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):
              const Icon(Icons.send_rounded),
            label:Text(sending?'جارٍ إرسال الطلب…':'إرسال طلب الانضمام')),
          if(trackingUnconfirmed&&trackingCode!=null)...[
            const SizedBox(height:10),
            OutlinedButton.icon(onPressed:busy?null:openTracking,icon:const Icon(Icons.track_changes_rounded),
              label:const Text('التحقق من وصول الطلب')),
          ],
          support(),
        ]))),
    ));
  }
}

class TechnicianProfileChangePage extends StatefulWidget {
  final String trackingCode;
  const TechnicianProfileChangePage({super.key,required this.trackingCode});
  @override State<TechnicianProfileChangePage> createState()=>_TechnicianProfileChangePageState();
}
class _TechnicianProfileChangePageState extends State<TechnicianProfileChangePage>{
  final form=GlobalKey<FormState>();
  final name=TextEditingController(),phone=TextEditingController(),whatsapp=TextEditingController(),bio=TextEditingController(),details=TextEditingController();
  final picker=ImagePicker();
  Map<String,dynamic>? profile,latest;
  List<ServiceCategory> choices=[];
  final originals=<String>[],kept=<String>[];
  final gallery=<Uint8List>[];
  Uint8List? avatar;
  String? revision,category,area,error,notice;
  String photoAction='keep';
  bool loading=true,sending=false,picking=false,pending=false,consent=false,uncertain=false;
  bool get busy=>loading||sending||picking;
  @override void initState(){super.initState();load();}
  @override void dispose(){for(final c in [name,phone,whatsapp,bio,details]){c.dispose();}super.dispose();}
  Future<void> load() async{
    setState((){loading=true;error=null;});
    try{
      final r=await http.post(Directory.endpoint('rpc/khidmatak_profile_change_context'),headers:Directory.headers,
        body:jsonEncode({'p_tracking_code':widget.trackingCode})).timeout(const Duration(seconds:20));
      if(!mounted)return;
      if(r.statusCode==429||r.statusCode==420)throw const DirectoryRateLimited();
      if(r.statusCode!=200){throw Exception();}
      final data=Map<String,dynamic>.from(jsonDecode(r.body) as Map);
      if(data['status']!='ready'){
        setState((){profile=null;error='لا يوجد ملف فني مقبول مرتبط بهذا الرمز. تواصل مع الإدارة.';});return;
      }
      final p=Map<String,dynamic>.from(data['profile'] as Map);
      final rev=data['revision'] as String;
      List<ServiceCategory> cats=[];
      try{cats=(await Directory.categoryRows()).map(ServiceCategory.fromJson).toList();}catch(_){}
      if(!mounted)return;
      setState((){
        profile=p;revision=rev;choices=cats;latest=data['latest'] is Map?Map<String,dynamic>.from(data['latest'] as Map):null;
        pending=data['has_pending']==true;name.text=(p['name']??'').toString();phone.text=(p['phone']??'').toString();
        whatsapp.text=(p['whatsapp']??'').toString();bio.text=(p['description']??'').toString();details.text=(p['details']??'').toString();
        category=cats.any((c)=>c.id==p['category_id'])?p['category_id'] as String:null;
        area=northBasraAreas.contains(p['area'])?p['area'] as String:null;
        originals..clear()..addAll((p['portfolio_urls'] as List? ?? []).whereType<String>());
        kept..clear()..addAll(originals);gallery.clear();avatar=null;photoAction='keep';consent=false;uncertain=false;
      });
    }catch(e){if(mounted)setState(()=>error=e is DirectoryRateLimited?'محاولات كثيرة. انتظر دقيقة ثم حاول مجدداً.':'تعذر جلب الملف. تأكد من الإنترنت ومن تنفيذ ملف تحديث قاعدة البيانات.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> refresh() async{
    if(busy)return;
    if(profile!=null&&!pending&&!uncertain){
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('تحديث بيانات الملف'),content:const Text('سيتم تجاهل التعديلات غير المرسلة وتحميل البيانات الحالية.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('تحديث'))]));
      if(ok!=true||!mounted)return;
    }
    await load();
  }
  Future<void> pick(bool personal) async{
    if(busy||uncertain||(!personal&&kept.length+gallery.length>=6))return;
    setState((){picking=true;error=null;});
    try{
      final file=await picker.pickImage(source:ImageSource.gallery,maxWidth:personal?1280:1920,maxHeight:personal?1280:1920,imageQuality:92);
      if(file==null||!mounted)return;
      if(await file.length()>8*1024*1024)throw Exception();
      final bytes=await file.readAsBytes();
      if(bytes.isEmpty||bytes.length>8*1024*1024)throw Exception();
      final photo=await compute(compressApplicationPhoto,<String,Object>{'bytes':bytes,'avatar':personal});
      if(mounted)setState((){if(personal){avatar=photo;photoAction='replace';}else{gallery.add(photo);}});
    }catch(_){if(mounted)setState(()=>error='تعذر تجهيز الصورة. اختر صورة أخرى.');}
    finally{if(mounted)setState(()=>picking=false);}
  }
  Future<void> submit(String action) async{
    if(busy||pending||uncertain||profile==null||revision==null)return;
    FocusScope.of(context).unfocus();
    if(action=='update'){
      if(!(form.currentState?.validate()??false))return;
      if(kept.length+gallery.length>6){setState(()=>error='يرجى اختيار ست صور أعمال كحد أقصى.');return;}
      if(!consent){setState(()=>error='وافق على إرسال التعديلات للمراجعة.');return;}
    }else{
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(action=='pause'?'طلب إيقاف الظهور':'طلب إعادة الظهور'),content:const Text('سيتم إرسال الطلب للإدارة للتحقق والمراجعة. لن يتغير الظهور حتى تتم الموافقة.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('إرسال الطلب'))]));
      if(ok!=true||!mounted||busy)return;
    }
    final payload=<String,dynamic>{'consent':true,'revision':revision,'action':action,
      if(action=='update')...{'name':name.text.trim(),'category_id':category,'area':area,'phone':applicationPhone(phone.text),'whatsapp':applicationPhone(whatsapp.text),'description':bio.text.trim(),'details':details.text.trim(),'photo_action':photoAction,'photo_data':avatar==null?null:base64Encode(avatar!),'portfolio_keep':kept.toList(),'portfolio_data':gallery.map(base64Encode).toList()}};
    final key=createApplicationTrackingCode();
    setState((){sending=true;error=null;notice=null;});
    try{
      final r=await http.post(Directory.endpoint('rpc/khidmatak_submit_profile_change'),headers:Directory.headers,
        body:jsonEncode({'p_tracking_code':widget.trackingCode,'p_request_key':key,'p_request':payload})).timeout(const Duration(seconds:60));
      if(!mounted)return;
      if(r.statusCode>=200&&r.statusCode<300){
        final status=jsonDecode(r.body);
        if(status=='received'){
          setState((){pending=true;notice='تم استلام طلبك. ستبقى بياناتك الحالية كما هي إلى أن تتم مراجعته.';gallery.clear();avatar=null;});
          await load();return;
        }
        if(status=='pending'){setState(()=>notice='لديك طلب قيد المراجعة بالفعل.');await load();return;}
        setState(()=>error=switch(status){'stale'=>'تغير ملفك أثناء التعديل. حدّث البيانات أولاً.','busy'=>'الطلبات كثيرة حالياً. حاول لاحقاً.','duplicate'=>'أحد الأرقام مرتبط بفني آخر. تواصل مع الإدارة.','no_change'=>'لم يتم تغيير أي بيانات.','unavailable'=>'لا يمكن تنفيذ الطلب حالياً. تواصل مع الإدارة.',_=>'تعذر إرسال الطلب.'});return;
      }
      if(r.statusCode==429||r.statusCode==420){setState(()=>error='محاولات كثيرة. انتظر دقيقة قبل إعادة الإرسال.');return;}
      Map<String,dynamic> e={};try{e=Map<String,dynamic>.from(jsonDecode(r.body) as Map);}catch(_){}
      if(e['message']=='INVALID_PROFILE_CHANGE'||e['message']=='INVALID_IMAGE'||e['code']=='PGRST202'){
        setState(()=>error=e['message']=='INVALID_IMAGE'?'إحدى الصور غير مناسبة.':e['code']=='PGRST202'?'ميزة تعديل الملف غير متاحة حالياً.':'تحقق من البيانات المدخلة.');
      }else{throw Exception();}
    }catch(_){if(mounted)setState((){uncertain=true;error='لم نستطع تأكيد وصول الطلب. حدّث الحالة أولاً قبل إرسال طلب جديد.';});}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Widget section(List<Widget> children)=>Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(16),decoration:panelDecoration(context,radius:20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
  Widget title(String t)=>Padding(padding:const EdgeInsets.only(bottom:12),child:Text(t,style:Theme.of(context).textTheme.titleMedium));
  Widget field(TextEditingController c,String label,int max,{int lines=1,bool number=false,bool required=false})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(controller:c,enabled:!busy&&!uncertain,maxLength:max,maxLines:lines,textDirection:number?TextDirection.ltr:TextDirection.rtl,keyboardType:number?TextInputType.phone:lines>1?TextInputType.multiline:TextInputType.name,decoration:InputDecoration(labelText:label),validator:(v)=>number&&applicationPhone(v??'')==null?'أدخل رقم هاتف عراقياً صحيحاً':required&&(v??'').trim().length<2?'أدخل الاسم الكامل':null));
  Widget image(String? url){final uri=Uri.tryParse(url??'');return uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&uri.userInfo.isEmpty?Image.network(uri.toString(),fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Center(child:Icon(Icons.broken_image_outlined))):const Center(child:Icon(Icons.person_outline_rounded,size:40));}
  Widget item(Widget picture,VoidCallback? onTap,IconData icon,String hint)=>Stack(fit:StackFit.expand,children:[ClipRRect(borderRadius:BorderRadius.circular(12),child:picture),Positioned(top:0,left:0,child:Material(color:Colors.black54,shape:const CircleBorder(),child:IconButton(onPressed:onTap,tooltip:hint,icon:Icon(icon,color:Colors.white,size:20))))]);
  @override Widget build(BuildContext context){
    final p=profile, last=latest;
    final disabled=busy||uncertain;
    return PopScope(canPop:!sending&&!picking,child:Scaffold(appBar:AppBar(title:const Text('إدارة ملف الفني'),actions:[IconButton(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh),tooltip:'تحديث')]),body:SafeArea(child:Form(key:form,child:ListView(padding:const EdgeInsets.all(16),children:[
      if(loading||sending||picking)const LinearProgressIndicator(),
      if(notice!=null)section([Text(notice!)]),
      if(last!=null)section([title('آخر طلب'),Text(switch(last['status']){'approved'=>'تمت الموافقة','rejected'=>'لم تتم الموافقة',_=>'قيد المراجعة'}),if(last['status']=='rejected')Text((last['reason']??'').toString())]),
      if(pending)section([title('طلب قيد المراجعة'),const Text('بانتظار مراجعة الإدارة. يمكنك متابعة الحالة هنا.'),OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('تحديث الحالة'))]),
      if(p!=null&&!pending&&!loading)...[
        section([title('حالة الظهور'),Text(p['active']==true?'الملف منشور في الدليل':'الملف غير منشور'),const SizedBox(height:8),OutlinedButton.icon(onPressed:disabled?null:()=>submit(p['active']==true?'pause':'resume'),icon:Icon(p['active']==true?Icons.pause_circle_outline:Icons.play_circle_outline),label:Text(p['active']==true?'طلب إيقاف الظهور':'طلب إعادة الظهور'))]),
        section([title('بيانات الملف'),field(name,'اسم الفني',120,required:true),DropdownButtonFormField<String>(value:category,items:choices.map((c)=>DropdownMenuItem(value:c.id,child:Text(c.name))).toList(),isExpanded:true,decoration:const InputDecoration(labelText:'القسم'),onChanged:disabled?null:(v)=>setState(()=>category=v),validator:(v)=>v==null?'اختر القسم':null),const SizedBox(height:12),DropdownButtonFormField<String>(value:area,items:northBasraAreas.map((a)=>DropdownMenuItem(value:a,child:Text(a))).toList(),decoration:const InputDecoration(labelText:'منطقة العمل'),onChanged:disabled?null:(v)=>setState(()=>area=v),validator:(v)=>v==null?'اختر المنطقة':null),const SizedBox(height:12),field(phone,'رقم الهاتف',20,number:true),field(whatsapp,'رقم واتساب',20,number:true),field(bio,'نبذة عن العمل',500,lines:3),field(details,'تفاصيل العمل',2000,lines:5)]),
        section([title('الصورة الشخصية'),Center(child:SizedBox(width:112,height:112,child:ClipRRect(borderRadius:BorderRadius.circular(24),child:avatar!=null?Image.memory(avatar!,fit:BoxFit.cover):photoAction=='remove'?const Icon(Icons.person_outline,size:48):image(p['photo_url']?.toString())))),const SizedBox(height:10),OutlinedButton.icon(onPressed:disabled?null:()=>pick(true),icon:const Icon(Icons.add_a_photo_outlined),label:const Text('تغيير الصورة')),Wrap(alignment:WrapAlignment.center,children:[TextButton(onPressed:disabled?null:()=>setState((){photoAction='remove';avatar=null;}),child:const Text('إزالة الصورة')),if(photoAction!='keep')TextButton(onPressed:disabled?null:()=>setState((){photoAction='keep';avatar=null;}),child:const Text('استعادة الحالية'))])]),
        section([title('معرض الأعمال (${kept.length+gallery.length}/6)'),const Text('اختر الصور الحالية التي تريد الاحتفاظ بها ويمكنك إضافة صور جديدة.'),const SizedBox(height:10),GridView.count(crossAxisCount:3,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:8,mainAxisSpacing:8,children:[for(final url in originals)item(Opacity(opacity:kept.contains(url)?1:.35,child:image(url)),disabled?null:()=>setState((){if(kept.contains(url)){kept.remove(url);}else if(kept.length+gallery.length<6){kept.add(url);}}),kept.contains(url)?Icons.check_circle:Icons.add_circle_outline,kept.contains(url)?'إزالة من الطلب':'الاحتفاظ بالصورة'),for(final bytes in gallery)item(Image.memory(bytes,fit:BoxFit.cover,cacheWidth:320),disabled?null:()=>setState(()=>gallery.remove(bytes)),Icons.close,'إزالة الصورة'),if(kept.length+gallery.length<6)OutlinedButton(onPressed:disabled?null:()=>pick(false),child:const Icon(Icons.add_photo_alternate_outlined))])]),
        CheckboxListTile(value:consent,onChanged:disabled?null:(v)=>setState(()=>consent=v??false),title:const Text('أوافق على إرسال التعديلات والصور للإدارة ونشرها بعد المراجعة.'),controlAffinity:ListTileControlAffinity.leading),
        FilledButton.icon(onPressed:disabled||choices.isEmpty?null:()=>submit('update'),icon:const Icon(Icons.send_outlined),label:Text(sending?'جارٍ الإرسال…':'إرسال طلب التعديل')),
      ],
      if(error!=null)Padding(padding:const EdgeInsets.all(12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(uncertain||p==null)OutlinedButton(onPressed:busy?null:load,child:const Text('تحديث الحالة')),
      TextButton.icon(onPressed:sending?null:()=>contact(context,adminWhatsApp,true),icon:const Icon(Icons.chat_outlined),label:const Text('التواصل مع الإدارة')),
    ])))));
  }
}

// Embedded, resized copy of the owner's supplied public profile photo.
// Keeping it in the source avoids a new asset folder or a network request.
// Decoding the bytes is lazy, when the developer page is first displayed.
const String _developerPortraitBase64 =
  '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'
  'uXwABMR6Md+nAy8AAAA=';
final Uint8List _developerPortraitBytes=base64Decode(_developerPortraitBase64);

class DeveloperProfilePage extends StatelessWidget {
  const DeveloperProfilePage({super.key});
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    const photoSize=116.0;
    return Scaffold(
      appBar:AppBar(title:const Text('عن المطور')),
      body:SafeArea(top:false,child:ListView(
        padding:const EdgeInsets.fromLTRB(16,6,16,24),children:[
          Container(
            padding:const EdgeInsets.fromLTRB(15,21,15,19),
            decoration:panelDecoration(context,radius:20).copyWith(
              border:Border.all(color:accentColor(context).withOpacity(.48))),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Center(child:ClipOval(child:Image.memory(_developerPortraitBytes,
                width:photoSize,height:photoSize,fit:BoxFit.cover,
                cacheWidth:mediaDecodeWidth(context,photoSize,min:128,max:512),
                semanticLabel:'الصورة الشخصية للمطور',
                errorBuilder:(_,__,___)=>Container(
                  width:photoSize,height:photoSize,color:accentWash(context),
                  child:Icon(Icons.person_outline_rounded,color:accentColor(context),size:54)),
              ))),
              const SizedBox(height:14),
              Text('حيدر عبدالعباس محمد',textAlign:TextAlign.center,
                style:theme.textTheme.titleLarge?.copyWith(fontSize:22,fontWeight:FontWeight.w700)),
              const SizedBox(height:3),
              Text('Software Developer',textDirection:TextDirection.ltr,textAlign:TextAlign.center,
                style:theme.textTheme.bodyMedium?.copyWith(color:accentColor(context),fontWeight:FontWeight.w700)),
              const SizedBox(height:5),
              Text('مطور تطبيقات ومواقع إلكترونية',textAlign:TextAlign.center,
                style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
              const SizedBox(height:13),
              Center(child:Container(
                padding:const EdgeInsets.symmetric(horizontal:13,vertical:7),
                decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(30)),
                child:Row(mainAxisSize:MainAxisSize.min,children:[
                  Icon(Icons.location_on_outlined,color:accentColor(context),size:18),
                  const SizedBox(width:5),
                  Flexible(child:Text('العراق • البصرة • القرنة',textAlign:TextAlign.center,
                    style:theme.textTheme.bodySmall?.copyWith(color:theme.colorScheme.onSurface,fontSize:13))),
                ]),
              )),
            ]),
          ),
          const SizedBox(height:15),
          const SettingsSection(title:'مجالات العمل',children:[
            _DeveloperServiceRow(icon:Icons.smartphone_rounded,title:'تطوير تطبيقات الهواتف'),
            _DeveloperServiceRow(icon:Icons.language_rounded,title:'تصميم المواقع الإلكترونية'),
            _DeveloperServiceRow(icon:Icons.dashboard_outlined,title:'تطوير لوحات الإدارة'),
          ]),
          const SizedBox(height:16),
          FilledButton.icon(
            onPressed:()=>contact(context,developerWhatsApp,true),
            icon:const Icon(Icons.chat_outlined),
            label:const Text('تواصل مع المطور'),
            style:FilledButton.styleFrom(minimumSize:const Size(0,49))),
          const SizedBox(height:16),
          Text('Designed & Developed by Hayder',
            textDirection:TextDirection.ltr,textAlign:TextAlign.center,
            style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context),fontSize:12)),
        ],
      )),
    );
  }
}

// These are descriptive professional services, not additional navigation.
class _DeveloperServiceRow extends StatelessWidget {
  final IconData icon;
  final String title;
  const _DeveloperServiceRow({required this.icon,required this.title});
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.symmetric(horizontal:14,vertical:12),
    child:Row(children:[
      Container(width:38,height:38,decoration:BoxDecoration(
        color:accentWash(context),borderRadius:BorderRadius.circular(11)),
        child:Icon(icon,color:accentColor(context),size:23)),
      const SizedBox(width:12),
      Expanded(child:Text(title,style:Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight:FontWeight.w700,fontSize:15))),
    ]),
  );
}

// Share the permanent official landing page, independent of network state.
class ShareAppCard extends StatefulWidget {
  const ShareAppCard({super.key});
  @override State<ShareAppCard> createState()=>_ShareAppCardState();
}

class _ShareAppCardState extends State<ShareAppCard> {
  bool _sharing=false;
  Future<void> _share(BuildContext context) async {
    if(_sharing)return;
    final render=context.findRenderObject();
    final Rect? origin=render is RenderBox&&render.hasSize
        ?render.localToGlobal(Offset.zero)&render.size:null;
    setState(()=>_sharing=true);
    try{
      if(!mounted)return;
      const description='KHIDMATAK | خدماتك\n'
          'كل الخدمات المنزلية في مكان واحد. اختر الفني المناسب حسب اختصاصه ومنطقته، وتواصل معه مباشرة.';
      final message='$description\n\nتحميل التطبيق:\n$officialSiteUrl';
      await Share.share(message,subject:'KHIDMATAK | خدماتك',sharePositionOrigin:origin);
    }catch(_){
      if(mounted)ScaffoldMessenger.of(this.context).showSnackBar(
        const SnackBar(content:Text('تعذر فتح المشاركة. حاول مرة أخرى.')));
    }finally{
      if(mounted)setState(()=>_sharing=false);
    }
  }
  @override Widget build(BuildContext context)=>Builder(builder:(tileContext)=>SettingsRow(
    icon:Icons.share_outlined,title:'مشاركة التطبيق',
    trailing:_sharing?const SettingsProgress():null,
    onTap:_sharing?null:()=>_share(tileContext),
  ));
}

// Legal information for the current directory workflow. Review with the
// operator before store publication, and keep it consistent with actual use.
class PolicySection {
  final String heading,body;
  const PolicySection(this.heading,this.body);
}

const privacySections=<PolicySection>[
  PolicySection('حول خدماتك',
    'KHIDMATAK دليل للخدمات المنزلية تديره إدارة خدماتك. يتيح تصفح الأقسام واختيار الفنيين والتواصل معهم مباشرة. لا يتطلب تصفح الدليل إنشاء حساب للزبون.'),
  PolicySection('بيانات الزبائن وتفضيلات الجهاز',
    'يحفظ التطبيق على جهازك تفضيلات المظهر، والمنطقة التي تختارها يدوياً ضمن شمال البصرة، وقائمة الفنيين المفضلين، وحالة إكمال شاشة التعريف، ومعرّفات الإشعارات التي قرأتها. حالة القراءة محفوظة على الجهاز فقط ولا تُرسل إلى الإدارة. يطلب التطبيق الرسائل العامة أثناء فتحه، ويمكنه استقبال إشعارات النظام عبر Firebase Cloud Messaging بعد السماح بها. لا يطلب التطبيق في هذه النسخة موقع GPS الدقيق أو معلومات الدفع، ولا ينشئ حساباً للزبون. يمكن إزالة هذه التفضيلات بمسح بيانات التطبيق من إعدادات الجهاز.'),
  PolicySection('إشعارات النظام',
    'تستخدم خدماتك Firebase Cloud Messaging من Google لتوصيل التنبيهات عند فتح التطبيق أو في الخلفية. عند السماح بالإشعارات، يُسجَّل رمز توصيل الإشعارات ورقم الإصدار وبصمات رقمية لرموز متابعة طلباتك لدى الخادم؛ لا تُرسل أسماء أو أرقام هواتف أو رموز متابعة في نص الإشعار. يمكنك تعطيل الإشعارات من إعدادات Android؛ عند فتح التطبيق مجدداً يحاول إزالة تسجيل جهازك لدى الخادم. تُزال تسجيلات الأجهزة غير النشطة بعد 90 يوماً من عدم النشاط عند تشغيل خدمة الإرسال. يبقى مركز الإشعارات داخل التطبيق متاحاً.'),
  PolicySection('التصفح دون اتصال',
    'يعرض التطبيق آخر بيانات منشورة محفوظة محلياً للأقسام والفنيين والإشعارات لمدة تصل إلى سبعة أيام عند تعذر تحديثها، وبالإعلانات لمدة يوم واحد. تُزال النسخ المنتهية عند فحصها أو تُستبدل بالبيانات الجديدة. قد تُحفظ الصور التي عُرضت في ذاكرة التخزين المؤقت على الجهاز. قد تكون هذه المعلومات قديمة، وتتم مزامنتها عند نجاح الاتصال مجدداً. يمكنك إزالة النسخ المحلية بمسح بيانات التطبيق من إعدادات الجهاز. الاتصال وواتساب والبلاغات تحتاج إلى خدمة الاتصال المناسبة.'),
  PolicySection('بيانات الفنيين المنشورة',
    'عند طلب الانضمام، قد يرسل الفني إلى الإدارة اسمه ورقم هاتفه وتخصصه ومنطقة عمله ونبذة عن خدماته عبر واتساب. وبعد موافقة الإدارة وإذن الفني بالنشر، يمكن عرض اسمه وتخصصه ومنطقته ونبذة وتفاصيل العمل ورقم الهاتف أو واتساب والصورة وصور الأعمال إن توفرت. هذه المعلومات المنشورة متاحة لزوار الدليل، ويمكن مشاركتها من خلال زر المشاركة. لا ترسل معلومات حساسة غير لازمة للنشر.'),
  PolicySection('طلب الانضمام كفني',
    'عند إرسال النموذج، تُحفظ بيانات العمل والأرقام والصور في قائمة خاصة بالإدارة. لا تُنشر للزبائن إلا بعد مراجعة الإدارة وقبول الطلب. تتم إزالة النسخ المؤقتة للصور من الطلب عند قبوله أو رفضه. تظل بيانات الطلب ونتيجة المراجعة محفوظة لدى الإدارة. قد تتواصل الإدارة للتحقق من ملكية الرقم قبل النشر.'),
  PolicySection('متابعة طلب الانضمام',
    'يُنشئ التطبيق رمز متابعة عشوائياً خاصاً بك قبل إرسال الطلب. تُحفظ أحدث عشرة رموز على جهازك، وتحتفظ قاعدة البيانات ببصمة SHA-256 للرمز بدلاً من الرمز الصريح. من يملك الرمز الكامل يستطيع الاستعلام عن حالة الطلب وتواريخ المراجعة وسبب الرفض إن وجد، دون عرض بيانات الاتصال أو الصور المرفقة. لا تشارك الرمز مع الآخرين. يمكنك إزالة الرمز المحلي دون إلغاء الطلب، أو استخدام نسخة منه على جهاز آخر.'),
  PolicySection('البلاغات والاتصال بالخادم',
    'إذا اخترت الإبلاغ عن معلومات غير صحيحة، يرسل التطبيق معرّف الفني وسبب البلاغ المختار إلى قاعدة البيانات لمراجعة الإدارة. تُستخدم Supabase لاستضافة بيانات الدليل والإعلانات والبلاغات. وقد تسجل خدمات الاستضافة والاتصال سجلات تقنية مثل عنوان IP ووقت الطلب لأغراض تشغيل الخدمة وأمنها.'),
  PolicySection('تشخيص الأخطاء التقنية',
    'يمكن للتطبيق إرسال تصنيف مختصر للخطأ ورقم إصدار البناء إلى نظام التشخيص، مع وقت الاستلام الذي يحدده الخادم. لا تُرسل رسائل الأخطاء الخام أو سجل الاستدعاءات أو أرقام الهواتف أو معرّفات الأجهزة أو الموقع من خلال هذا النظام. التقارير مجمّعة، وتُزال السجلات القديمة عند استقبال تقارير جديدة بعد نحو 30 يوماً. يمكنك إيقاف التشخيص من الإعدادات؛ عند الإيقاف تُزال التقارير المحلية المعلقة ولا تُرسل تقارير جديدة، وقد يكمل طلب بدأ قبل الإيقاف. سجلات الاتصال التقنية العادية لخدمة الاستضافة منفصلة عن نظام التشخيص.'),
  PolicySection('طلبات تعديل الملف',
    'يمكن للفني المقبول استخدام رمز المتابعة الخاص به لطلب تعديل بيانات الملف أو إيقاف عرضه أو إعادته. يجب الحفاظ على سرية الرمز. تُحفظ التعديلات والصور الجديدة في طلب خاص إلى حين مراجعته، ولا تتغير البيانات المنشورة قبل موافقة الإدارة بعد التحقق من ملكية الملف. يمكن متابعة حالة الطلب وسبب رفضه من التطبيق.'),
  PolicySection('الحماية من إساءة الاستخدام',
    'تُطبّق حدود على الطلبات العامة والبلاغات في خادم الدليل. تُستخدم مؤشرات اتصال مجزأة ومؤقتة لقياس كثافة الطلبات، دون تخزين عنوان الاتصال الخام في عدادات الحماية. هذه العدادات ليست سجلاً لمتابعة سلوك الزبائن أو إحصاءات للفنيين.'),
  PolicySection('إحصائيات الاستخدام',
    'تُرسل الإحصائيات نوع الإجراء ومعرّف الإعلان أو الفني أو القسم المنشور فقط، بهدف معرفة أعداد المشاهدات وفتح الملفات وضغطات التواصل. لا تُرسل أسماء الزبائن أو أرقامهم أو نصوص البحث أو الرسائل أو معرّفات أجهزتهم. تُحفظ العدادات اليومية المجمّعة في قاعدة البيانات، وتزال الأيام الأقدم من 90 يوماً عند استقبال دفعات جديدة. يمكن تعطيل الإحصائيات من الإعدادات؛ تحذف الدفعات المحلية المعلقة، وقد يكمل طلب بدأ قبل الإيقاف. لا تعني ضغطة التواصل نجاح مكالمة أو إرسال رسالة. سجلات الاتصال والحماية التقنية منفصلة.'),
  PolicySection('المشاركة والروابط الخارجية',
    'عند اختيار الاتصال أو واتساب أو مشاركة المحتوى أو فتح إعلان خارجي، ينتقل التحكم إلى التطبيق أو الموقع الذي تختاره. يخضع استخدام هذه الخدمات الخارجية لسياسات مزوديها. وقد تُحمّل الصور والإعلانات من خوادم خارجية تستقبل بيانات الاتصال التقنية. لا يستخدم التطبيق معرّفاً إعلانياً للزبون أو ملفات تتبع عبر المواقع.'),
  PolicySection('الحماية والاحتفاظ والحذف',
    'تُرسل طلبات الدليل عبر اتصال HTTPS، وتُقيّد صلاحيات تعديل قاعدة البيانات بحسابات الإدارة. تبقى ملفات الفنيين والبلاغات محفوظة إلى حين مراجعتها أو إزالتها، ولا توجد مدة حذف تلقائي محددة في هذه النسخة. تعطيل ملف الفني يخفيه من الدليل ولا يعني حذفه من قاعدة البيانات. يمكن طلب تصحيح البيانات أو إيقاف عرضها أو حذفها من الإدارة، مع مراعاة الحاجة التشغيلية وأي التزامات نظامية.'),
  PolicySection('طلبات الخصوصية والتواصل',
    'للاستفسارات المتعلقة بالخصوصية أو لطلب تصحيح أو إزالة بياناتك الشخصية المنشورة، تواصل مع إدارة خدماتك عبر زر التواصل أدناه. قد تطلب الإدارة معلومات كافية للتحقق من ملكيتك للبيانات قبل تنفيذ الطلب.'),
];

const termsSections=<PolicySection>[
  PolicySection('طبيعة الخدمة',
    'خدماتك دليل يربط الزبائن بالفنيين المستقلين. يستطيع الزبون اختيار الفني المناسب والاتصال به مباشرة. لا ينفذ التطبيق الأعمال المنزلية بنفسه، ولا يدير الحجوزات أو المدفوعات في هذه النسخة.'),
  PolicySection('اختيار الفني والاتفاق على العمل',
    'يتفق الزبون والفني مباشرة على تفاصيل الخدمة والسعر وموعد التنفيذ وأي ضمان مطلوب. يُنصح بالتحقق من هوية الفني ومؤهلاته المناسبة للعمل، والاتفاق بوضوح على التكلفة ونطاق العمل قبل البدء، خصوصاً في الخدمات التي تتطلب خبرة متخصصة.'),
  PolicySection('التزامات الفني',
    'على الفني تقديم معلومات صحيحة ومحدثة، والحصول على إذن أصحاب أي صور أو بيانات يقدمها للنشر. ويجب احترام خصوصية الزبائن وتنفيذ الأعمال بصورة آمنة ومهنية. تراجع الإدارة طلبات الانضمام وقد توقف عرض المعلومات غير الدقيقة أو المخالفة.'),
  PolicySection('الاستخدام المقبول',
    'يُستخدم الدليل للبحث عن الخدمات والتواصل بشأنها. لا يجوز استخدام بيانات الفنيين للإزعاج أو الاحتيال أو جمع الأرقام بالجملة أو نشر بيانات شخصية دون إذن. كما لا يجوز إرسال بلاغات كاذبة أو إساءة استخدام التطبيق.'),
  PolicySection('الإعلانات والبلاغات',
    'قد يعرض التطبيق إعلانات أو روابط خارجية. اقرأ شروط العرض عند التعامل مع أي جهة معلنة. إذا وجدت خطأ في معلومات فني، استخدم زر الإبلاغ لتتمكن الإدارة من مراجعته.'),
  PolicySection('المسؤولية والتغييرات',
    'تعرض الإدارة معلومات الدليل وتسعى إلى تحديثها، لكن وجود فني في الدليل لا يعد ضماناً لجودة كل عمل. تقع مسؤولية تنفيذ الخدمة والاتفاق عليها على أطرافها، دون المساس بحقوق المستخدم التي تكفلها القوانين المعمول بها. قد تُحدّث هذه الشروط عند تغيير وظائف التطبيق.'),
];

class PolicyPage extends StatelessWidget {
  final bool privacy;
  const PolicyPage({super.key,required this.privacy});

  Future<void> openPrivacyWebsite(BuildContext context) async{
    try{
      if(await launchUrl(Uri.parse(officialPrivacyUrl),mode:LaunchMode.externalApplication))return;
    }catch(_){}
    if(!context.mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:const Text('تعذر فتح صفحة الخصوصية على الإنترنت.'),
      action:SnackBarAction(label:'نسخ الرابط',onPressed:(){
        Clipboard.setData(const ClipboardData(text:officialPrivacyUrl));
      }),
    ));
  }

  Future<void> contactPrivacy(BuildContext context) async{
    final link=Uri.https('wa.me','/$adminWhatsApp',{
      'text':'السلام عليكم، لدي استفسار أو طلب متعلق بالخصوصية في تطبيق KHIDMATAK.\nتفاصيل الطلب: ',
    });
    try{
      if(!await launchUrl(link,mode:LaunchMode.externalApplication)){
        throw Exception('Unable to open WhatsApp');
      }
    }catch(_){
      if(!context.mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:const Text('تعذر فتح واتساب. يمكنك نسخ رقم الإدارة.'),
        action:SnackBarAction(label:'نسخ الرقم',onPressed:(){
          Clipboard.setData(const ClipboardData(text:'+$adminWhatsApp'));
        }),
      ));
    }
  }

  @override Widget build(BuildContext context){
    final sections=privacy?privacySections:termsSections;
    return Scaffold(
      appBar:AppBar(title:Text(privacy?'سياسة الخصوصية':'شروط الاستخدام')),
      body:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,24),children:[
        Text('آخر تحديث: 1 يناير 2027',
          style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
        const SizedBox(height:12),
        for(final section in sections)...[
          Container(decoration:panelDecoration(context),padding:const EdgeInsets.all(16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(section.heading,style:Theme.of(context).textTheme.titleMedium),
              const SizedBox(height:8),
              Text(section.body,style:Theme.of(context).textTheme.bodyMedium?.copyWith(height:1.75)),
            ]),
          ),
          const SizedBox(height:12),
        ],
        if(privacy)...[
          OutlinedButton.icon(onPressed:()=>openPrivacyWebsite(context),
            icon:const Icon(Icons.language),label:const Text('سياسة الخصوصية على الموقع الرسمي')),
          const SizedBox(height:8),
        ],
        if(privacy)FilledButton.icon(onPressed:()=>contactPrivacy(context),
          icon:const Icon(Icons.chat_outlined),label:const Text('التواصل بشأن الخصوصية')),
      ]),
    );
  }
}

// The public, read-only distribution row supplies the update download URL.
// Only an explicitly newer build and valid HTTPS URL enable the notice.
class AppUpdateInfo {
  final int build;
  final String version,message,maintenanceMessage;
  final Uri? download;
  final bool maintenanceMode,buildKnown;
  const AppUpdateInfo({required this.build,required this.version,
    required this.message,required this.download,
    this.maintenanceMode=false,this.maintenanceMessage='',this.buildKnown=true});
  static Future<AppUpdateInfo> fetch() async{
    // This single-row public configuration contains only customer-facing
    // settings. Selecting the row also supports the older 7.6 SQL schema.
    final rows=await Directory.getRows('khidmatak_app_distribution',{
      'select':'*','id':'eq.1','limit':'1',
    },requestTimeout:const Duration(seconds:5));
    if(rows.isEmpty)throw Exception('Distribution settings unavailable');
    final row=rows.first;
    final build=int.tryParse(row['latest_build']?.toString()??'');
    final buildKnown=build!=null&&build>0;
    final validBuild=build!=null&&build>=0?build:0;
    final rawVersion=(row['latest_version'] as String? ?? '').trim();
    final version=rawVersion.isEmpty?'${validBuild~/100}.${validBuild%100}':rawVersion;
    final rawLink=(row['download_url'] as String? ?? '').trim();
    final uri=Uri.tryParse(rawLink);
    final valid=uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&uri.userInfo.isEmpty;
    final rawMessage=(row['update_message'] as String? ?? '').trim();
    return AppUpdateInfo(build:validBuild,version:version,
      message:rawMessage,download:valid?uri:null,buildKnown:buildKnown,
      maintenanceMode:row['maintenance_mode']==true,
      maintenanceMessage:(row['maintenance_message'] as String? ?? '').trim());
  }
}

// One shared update state is used by automatic checks and the manual page.
// A failed request or unconfigured release must never be shown as up to date.
class UpdateCheckState {
  final bool checking;
  final AppUpdateInfo? info;
  final String? error;
  const UpdateCheckState({this.checking=false,this.info,this.error});
}

class AppUpdatesPage extends StatelessWidget {
  final ValueNotifier<UpdateCheckState> state;
  final VoidCallback onCheck,onDownload;
  const AppUpdatesPage({super.key,required this.state,required this.onCheck,required this.onDownload});

  Widget statusCard(BuildContext context,UpdateCheckState value){
    final theme=Theme.of(context);
    final info=value.info;
    var color=accentColor(context);
    var icon=Icons.system_update_alt_rounded;
    String title,subtitle;
    if(value.checking){
      title='جارٍ التحقق من التحديثات…';
      subtitle='يرجى الانتظار قليلاً.';
    }else if(value.error!=null){
      color=theme.colorScheme.error;icon=Icons.cloud_off_rounded;
      title='تعذر التحقق من التحديثات';
      subtitle=value.error!;
    }else if(info==null){
      title='التحقق من التحديثات';
      subtitle='تحقق من توفر إصدار جديد للتطبيق.';
    }else if(info.build>appReleaseBuild){
      title='يتوفر تحديث جديد';
      subtitle=info.download==null
        ?'الإصدار ${info.version} • رابط التحميل غير متاح بعد.'
        :'الإصدار ${info.version}';
    }else{
      color=isNight(context)?const Color(0xFF91D8B1):const Color(0xFF236844);
      icon=Icons.check_circle_outline_rounded;
      if(info.build==appReleaseBuild){
        title='أنت تستخدم أحدث إصدار';
        subtitle='لا توجد تحديثات جديدة متاحة.';
      }else{
        title='لا يوجد تحديث متاح';
        subtitle='إصدارك أحدث من الإصدار المعلن في الخادم.';
      }
    }
    return Container(
      padding:const EdgeInsets.fromLTRB(17,21,17,20),
      decoration:panelDecoration(context,radius:20),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Center(child:Container(width:70,height:70,
          decoration:BoxDecoration(color:color.withOpacity(.13),shape:BoxShape.circle),
          child:value.checking?Center(child:SizedBox(width:32,height:32,
            child:CircularProgressIndicator(strokeWidth:2.6,color:color))):
            Icon(icon,color:color,size:40))),
        const SizedBox(height:12),
        Text(title,textAlign:TextAlign.center,
          style:theme.textTheme.titleLarge?.copyWith(color:color,fontSize:18)),
        const SizedBox(height:6),
        Text(subtitle,textAlign:TextAlign.center,
          style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
        if(info!=null&&info.build>appReleaseBuild&&info.message.trim().isNotEmpty)...[
          const SizedBox(height:12),Divider(height:1,color:borderColor(context)),
          const SizedBox(height:12),
          Text(info.message,textAlign:TextAlign.center,style:theme.textTheme.bodyMedium),
        ],
      ]),
    );
  }

  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return Scaffold(
      appBar:AppBar(title:const Text('تحديثات التطبيق')),
      body:SafeArea(top:false,child:ValueListenableBuilder<UpdateCheckState>(
        valueListenable:state,builder:(context,value,_){
          final info=value.info;
          final canDownload=!value.checking&&value.error==null&&info!=null&&
            info.buildKnown&&info.build>appReleaseBuild&&info.download!=null;
          final checkLabel=value.checking?'جارٍ التحقق…':value.error!=null?
            'إعادة المحاولة':'التحقق من التحديثات';
          return ListView(padding:const EdgeInsets.fromLTRB(16,6,16,24),children:[
            Container(
              padding:const EdgeInsets.symmetric(horizontal:16,vertical:24),
              decoration:panelDecoration(context,radius:21).copyWith(
                border:Border.all(color:accentColor(context).withOpacity(.45))),
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                const Center(child:BrandMark(size:82)),
                const SizedBox(height:16),
                const Center(child:BrandWordmark(fontSize:28)),
                const SizedBox(height:12),
                Text('الإصدار الحالي',textAlign:TextAlign.center,
                  style:theme.textTheme.bodyMedium?.copyWith(color:subtleText(context))),
                const SizedBox(height:4),
                Text(appVersion,textAlign:TextAlign.center,textDirection:TextDirection.ltr,
                  style:theme.textTheme.headlineSmall?.copyWith(
                    color:accentColor(context),fontSize:30,fontWeight:FontWeight.w700)),
              ]),
            ),
            const SizedBox(height:14),
            statusCard(context,value),
            const SizedBox(height:16),
            if(canDownload)...[
              FilledButton.icon(onPressed:onDownload,
                icon:const Icon(Icons.download_rounded),label:const Text('تحميل التحديث')),
              const SizedBox(height:8),
              OutlinedButton.icon(onPressed:onCheck,
                icon:const Icon(Icons.refresh_rounded),label:const Text('التحقق من التحديثات')),
            ]else FilledButton.icon(onPressed:value.checking?null:onCheck,
              icon:const Icon(Icons.refresh_rounded),label:Text(checkLabel)),
          ]);
        },
      )),
    );
  }
}

class UpdateNotice extends StatelessWidget {
  final AppUpdateInfo info;
  final VoidCallback onUpdate,onDismiss;
  const UpdateNotice({super.key,required this.info,required this.onUpdate,required this.onDismiss});
  @override Widget build(BuildContext context)=>Container(
    decoration:panelDecoration(context,radius:20),
    padding:const EdgeInsets.all(14),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:46,height:46,decoration:BoxDecoration(
          color:accentWash(context),borderRadius:BorderRadius.circular(13)),
          child:Icon(Icons.system_update_alt_rounded,color:accentColor(context),size:25)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('يتوفر تحديث جديد',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:4),
          Text('الإصدار ${info.version}',style:TextStyle(color:accentColor(context),fontWeight:FontWeight.w700)),
        ])),
        IconButton(tooltip:'لاحقاً',onPressed:onDismiss,icon:const Icon(Icons.close_rounded,size:20)),
      ]),
      if(info.message.isNotEmpty)...[
        const SizedBox(height:8),
        Text(info.message,style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:subtleText(context))),
      ],
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:OutlinedButton(onPressed:onDismiss,child:const Text('لاحقاً'))),
        const SizedBox(width:10),
        Expanded(child:FilledButton(onPressed:onUpdate,child:const Text('تحديث الآن'))),
      ]),
    ]),
  );
}

// Approved 07: sculpted dark console, shallow recessed inactive wells,
 // and a raised champagne-gold medallion. Lightweight Flutter decoration;
 // no raster artwork, 3D engine, or extra network dependencies.
class CircleNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const CircleNav({super.key,required this.index,required this.onSelect});
  static const icons=[Icons.home_outlined,Icons.grid_view_outlined,
    Icons.handyman_outlined,Icons.favorite_border_rounded,Icons.settings_outlined];
  static const activeIcons=[Icons.home_rounded,Icons.grid_view_rounded,
    Icons.handyman_rounded,Icons.favorite_rounded,Icons.settings_rounded];
  static const labels=['الرئيسية','الأقسام','للفنيين','المفضلة','الإعدادات'];
  @override Widget build(BuildContext context){
    const iconBand=44.0;
    const labelSize=DirectoryUi.navLabel;
    final scaled=MediaQuery.textScalerOf(context).scale(labelSize);
    final dark=isNight(context);
    final accent=accentColor(context);
    final motion=MediaQuery.of(context).disableAnimations?Duration.zero:const Duration(milliseconds:220);
    return LayoutBuilder(builder:(context,outer){
      final availableSlot=(outer.maxWidth-12)/icons.length;
      final compactLabels=availableSlot<scaled*4.3;
      final labelHeight=(scaled*1.35).ceilToDouble();
      return Container(
        height:iconBand+labelHeight+10,
        padding:const EdgeInsets.symmetric(horizontal:5,vertical:4),
        decoration:BoxDecoration(
          gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
            colors:dark?const [Color(0xFF353A38),Color(0xFF202524),Color(0xFF151918)]
              :const [Color(0xFFFFFFFF),Color(0xFFF9F7F1),Color(0xFFE9E3D7)],
            stops:const [0,.38,1]),
          borderRadius:BorderRadius.circular(26),
          border:Border.all(color:dark?const Color(0xFFB99A5B):const Color(0xFFD4C093),width:1),
          boxShadow:[
            BoxShadow(color:dark?const Color(0xFF0A0C0B):const Color(0xFFE1DACB),
              blurRadius:0,offset:const Offset(0,3)),
            BoxShadow(color:Colors.black.withOpacity(dark ? .21 : .09),blurRadius:9,offset:const Offset(0,5)),
          ]),
        child:LayoutBuilder(builder:(context,c){
          final slot=c.maxWidth/icons.length;
          final diameter=(slot-8).clamp(0.0,40.0).toDouble();
          final wellWidth=(slot-4).clamp(0.0,54.0).toDouble();
          final iconSize=DirectoryUi.navIcon.clamp(0.0,diameter*.76).toDouble();
          Widget label(int i)=>Text(labels[i],textAlign:TextAlign.center,
            maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:labelSize,fontWeight:i==index?FontWeight.w700:FontWeight.w400,
              height:1.15,color:i==index?accent:subtleText(context)));
          return Stack(clipBehavior:Clip.none,alignment:Alignment.center,children:[
            Positioned(top:0,left:0,right:0,height:iconBand,child:Row(
              textDirection:TextDirection.rtl,children:List.generate(icons.length,(i)=>
                Expanded(child:Center(child:AnimatedOpacity(
                  duration:motion,opacity:i==index?0:1,
                  child:Container(width:wellWidth,height:34,decoration:BoxDecoration(
                    borderRadius:BorderRadius.circular(18),
                    gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                      colors:dark?const [Color(0xFF101412),Color(0xFF262C29)]
                        :const [Color(0xFFE3DED4),Color(0xFFFAF8F3)]),
                    border:Border.all(color:dark?const Color(0xFF323936):const Color(0xFFE1D9CA)),
                  )),
                )))),
            )),
            AnimatedPositioned(
              duration:motion,curve:Curves.easeInOutCubic,
              right:slot*index+(slot-diameter)/2,top:(iconBand-diameter)/2-7,
              width:diameter,height:diameter,
              child:DecoratedBox(decoration:BoxDecoration(
                shape:BoxShape.circle,
                gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
                  colors:[Color(0xFFF4DDA0),Color(0xFFD7B978),Color(0xFFAD8645)],
                  stops:[0,.48,1]),
                border:Border.all(color:const Color(0xFFF5DC9D),width:1.25),
                boxShadow:[
                  BoxShadow(color:const Color(0xFF725731).withOpacity(.65),blurRadius:0,offset:const Offset(0,2)),
                  BoxShadow(color:Colors.black.withOpacity(.28),blurRadius:5,offset:const Offset(0,3)),
                ]),
                child:Padding(padding:const EdgeInsets.all(2),
                  child:DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,
                    border:Border.all(color:const Color(0xFF90703E).withOpacity(.55))))))),
            Column(children:[
              SizedBox(height:iconBand+(compactLabels?0:labelHeight),
                child:Row(textDirection:TextDirection.rtl,children:List.generate(icons.length,(i){
                  final selected=i==index;
                  return Expanded(child:Semantics(button:true,selected:selected,label:labels[i],
                    excludeSemantics:true,onTap:()=>onSelect(i),
                    child:Tooltip(message:labels[i],child:Material(
                      color:Colors.transparent,
                      child:InkWell(borderRadius:BorderRadius.circular(16),onTap:()=>onSelect(i),
                        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                          SizedBox(height:iconBand,child:Center(child:AnimatedSlide(
                            duration:motion,curve:Curves.easeOutCubic,offset:selected?const Offset(0,-.29):Offset.zero,
                            child:Icon(selected?activeIcons[i]:icons[i],size:iconSize,
                              color:selected?ink:(dark?const Color(0xFFCFD2CC):const Color(0xFF565C57)),
                              shadows:[Shadow(color:selected?Colors.white.withOpacity(.24):Colors.black.withOpacity(dark ? .65 : .12),
                                offset:const Offset(0,1.3),blurRadius:1.5)]),
                          ))),
                          if(!compactLabels)SizedBox(height:labelHeight,child:Center(child:label(i))),
                        ]),
                      ),
                    )),
                  ));
                }))),
              if(compactLabels)SizedBox(height:labelHeight,child:Center(
                child:ExcludeSemantics(child:label(index)))),
            ]),
          ]);
        }),
      );
    });
  }
}

class CategoryPage extends StatefulWidget {
  final ServiceCategory category;
  final ValueNotifier<DirectorySnapshot?> directory;
  final String initialArea;
  final Set<String> favorites;
  final ValueChanged<String> onFavorite;
  final ValueChanged<String> onFilters;
  const CategoryPage({super.key,required this.category,required this.directory,
    required this.initialArea,required this.favorites,required this.onFavorite,required this.onFilters});
  @override State<CategoryPage> createState()=>_CategoryPageState();
}
class _CategoryPageState extends State<CategoryPage>{
  late String area;
  final _searchController=TextEditingController();
  String query='';
  int _visible=20;
  void _clearSearch(){
    _searchController.clear();
    setState((){query='';_visible=20;});
  }
  void _changeArea(String? value){
    setState((){area=validRegionFilter(value);_visible=20;});
    widget.onFilters(area);
  }
  @override void dispose(){_searchController.dispose();super.dispose();}
  @override void initState(){
    super.initState();area=validRegionFilter(widget.initialArea);
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&widget.directory.value?.categories.any((c)=>c.id==widget.category.id)==true)
        AppAnalytics.record('category_view',widget.category.id);
    });
  }
  Widget _compactFilters(BuildContext context){
    final theme=Theme.of(context);
    return LayoutBuilder(builder:(context,box){
      final searchField=TextField(
        controller:_searchController,textInputAction:TextInputAction.search,
        style:theme.textTheme.bodyMedium?.copyWith(fontSize:14,height:1.3),
        onChanged:(s)=>setState((){query=s;_visible=20;}),
        decoration:InputDecoration(
          hintText:'ابحث عن فني',
          prefixIcon:Icon(Icons.search_rounded,color:subtleText(context),size:20),
          prefixIconConstraints:const BoxConstraints(minWidth:36,minHeight:48),
          suffixIconConstraints:const BoxConstraints(minWidth:36,minHeight:48),
          contentPadding:const EdgeInsets.symmetric(horizontal:9,vertical:12),
          suffixIcon:query.isEmpty?null:IconButton(
            tooltip:'مسح البحث',onPressed:_clearSearch,
            padding:EdgeInsets.zero,icon:const Icon(Icons.close_rounded,size:19)),
        ),
      );
      final region=PopupMenuButton<String>(
        tooltip:'اختيار المنطقة',
        initialValue:area,
        onSelected:(value){
          FocusManager.instance.primaryFocus?.unfocus();
          _changeArea(value);
        },
        itemBuilder:(_)=>regionOptions.map((value)=>PopupMenuItem<String>(
          value:value,child:Text(value),
        )).toList(),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
        child:Container(
          constraints:const BoxConstraints(minHeight:48),
          padding:const EdgeInsets.symmetric(horizontal:9,vertical:9),
          decoration:panelDecoration(context,radius:15),
          child:Row(children:[
            Expanded(child:Text(area,
              style:theme.textTheme.bodyMedium?.copyWith(fontSize:13,fontWeight:FontWeight.w700),
              maxLines:1,overflow:TextOverflow.ellipsis)),
            const SizedBox(width:3),
            Icon(Icons.keyboard_arrow_down_rounded,color:accentColor(context),size:19),
          ]),
        ),
      );
      // Keep the search on the right, and the region selector on the left.
      // Stack the inputs when accessibility text or the screen is too narrow.
      if(box.maxWidth<290||MediaQuery.textScalerOf(context).scale(14)>18){
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          searchField,const SizedBox(height:8),region,
        ]);
      }
      return Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
        Expanded(flex:3,child:searchField),const SizedBox(width:8),
        Expanded(flex:2,child:region),
      ]);
    });
  }
  @override Widget build(BuildContext context)=>ValueListenableBuilder<DirectorySnapshot?>(
    valueListenable:widget.directory,builder:(context,snapshot,_){
    final index=snapshot?.index;
    final category=index?.category(widget.category.id);
    if(snapshot==null||index==null||category==null){
      return Scaffold(appBar:AppBar(title:Text(widget.category.name)),body:const Center(
        child:EmptyState(text:'القسم غير متاح حالياً. عد إلى الصفحة الرئيسية لتحديث البيانات.')));
    }
    final terms=directorySearchTerms(query);
    final directoryEntries=index.categoryEntries(category.id);
    final results=index.searchCategory(category.id,area,terms);
    final count=results.length<_visible?results.length:_visible;
    return Scaffold(appBar:AppBar(title:Text(category.name,maxLines:1,overflow:TextOverflow.ellipsis)),body:DirectoryContent(child:ListView.builder(
      padding:const EdgeInsets.fromLTRB(16,3,16,16),
      keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount:1+count+(results.length>count?1:0),
      itemBuilder:(context,index){
        if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          CachedDirectoryNotice(snapshot:snapshot),
          _compactFilters(context),
          const SizedBox(height:15),
          SectionLabel('الفنيين',trailing:Container(
            padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),
            decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(9)),
            child:Text('${results.length} فني',style:TextStyle(color:accentColor(context),
              fontWeight:FontWeight.w700,fontSize:12)))),
          const SizedBox(height:9),
          if(results.isEmpty)...[
            EmptyState(text:directoryEntries.isEmpty?'لا يوجد فنيون منشورون في هذا القسم حالياً.':
              'لا يوجد فنيون مطابقون للمنطقة أو البحث.'),
            if(directoryEntries.isNotEmpty&&query.isNotEmpty)
              OutlinedButton.icon(onPressed:_clearSearch,icon:const Icon(Icons.close_rounded),
                label:const Text('مسح البحث')),
            if(directoryEntries.isNotEmpty&&area!=allAreas)
              TextButton.icon(onPressed:()=>_changeArea(allAreas),icon:const Icon(Icons.location_on_outlined),
                label:const Text('عرض جميع المناطق')),
          ],
        ]);
        if(index>count)return OutlinedButton(onPressed:()=>setState(()=>_visible+=20),child:const Text('عرض المزيد'));
        final t=results[index-1];
        return TechnicianCard(key:ValueKey(t.id),tech:t,category:category.name,showCategory:false,
          saved:widget.favorites.contains(t.id),
          onFavorite:(){widget.onFavorite(t.id);setState((){});},
          onDetail:() async {
            FocusManager.instance.primaryFocus?.unfocus();
            await Navigator.push(context, MaterialPageRoute(builder:(_)=>TechnicianDetail(tech:t,directory:widget.directory,
              category:category.name,isFavorite:()=>widget.favorites.contains(t.id),onFavorite:()=>widget.onFavorite(t.id))));
            if(mounted)setState((){});
          });
      },
    )));
  });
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
  final double size;
  const Avatar({super.key,required this.tech,this.size=58});
  @override Widget build(BuildContext context){
    final fallback=Container(width:size,height:size,color:gold.withOpacity(.16),
      child:Icon(Icons.person_outline_rounded,size:size*.53,color:Theme.of(context).colorScheme.primary));
    final photoUri=Uri.tryParse(tech.photo??'');
    final photo=photoUri!=null&&photoUri.scheme=='https'&&photoUri.host.isNotEmpty&&photoUri.userInfo.isEmpty?photoUri.toString():null;
    return ClipRRect(borderRadius:BorderRadius.circular(size*.30),child:photo==null||photo.isEmpty?fallback:
      CachedNetworkImage(imageUrl:photo,width:size,height:size,fit:BoxFit.cover,
        memCacheWidth:mediaDecodeWidth(context,size,min:64,max:320),
        placeholder:(_,__)=>fallback,errorWidget:(_,__,___)=>fallback));
  }
}
// A promotional placement only, never a quality or identity verification mark.
class FeaturedTechnicianBadge extends StatelessWidget {
  const FeaturedTechnicianBadge({super.key});
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:8,vertical:4),
    decoration:BoxDecoration(color:accentWash(context),borderRadius:BorderRadius.circular(9)),
    child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(Icons.star_rounded,size:15,color:accentColor(context)),
      const SizedBox(width:4),
      Flexible(child:Text('ظهور مميز',style:TextStyle(
        color:accentColor(context),fontSize:12,fontWeight:FontWeight.w700))),
    ]),
  );
}
// Convert common Iraqi local/international phone formats to a digits-only
// international number. This checks syntax, not ownership or WhatsApp status.
String? normalizedContactPhone(String? raw){
  if(raw==null||raw.trim().isEmpty)return null;
  const eastern='٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
  final value=raw.trim().split('').map((ch){
    final i=eastern.indexOf(ch);
    return i<0?ch:'${i%10}';
  }).join().replaceAll(RegExp(r'[\s().\-\u200E\u200F\u061C]'),'');
  if(!RegExp(r'^\+?[0-9]+$').hasMatch(value))return null;
  String international;
  if(value.startsWith('+')){
    international=value.substring(1);
  }else if(value.startsWith('00')){
    international=value.substring(2);
  }else if(value.startsWith('964')){
    international=value;
  }else if(value.startsWith('0')){
    international='964${value.substring(1)}';
  }else if(RegExp(r'^7[0-9]{9}$').hasMatch(value)){
    international='964$value';
  }else{
    // Do not guess the destination country for an ambiguous bare number.
    return null;
  }
  // Some stored Iraqi mobile numbers include both the country code and
  // the domestic trunk zero, such as +964 (0) 77... .
  if(RegExp(r'^96407[0-9]{9}$').hasMatch(international)){
    international='964${international.substring(4)}';
  }
  if(!RegExp(r'^[1-9][0-9]{6,14}$').hasMatch(international))return null;
  if(international.startsWith('964')&&(international.length<10||international.startsWith('9640')))return null;
  if(international.startsWith('9647')&&!RegExp(r'^9647[0-9]{9}$').hasMatch(international))return null;
  return international;
}
class TechnicianContactActions extends StatelessWidget {
  final Technician tech;
  final bool detail;
  const TechnicianContactActions({super.key,required this.tech,this.detail=false});
  @override Widget build(BuildContext context){
    final phone=normalizedContactPhone(tech.phone);
    final whatsapp=normalizedContactPhone(tech.whatsapp);
    final hasPhone=phone!=null;
    final hasWhatsapp=whatsapp!=null;
    if(!hasPhone&&!hasWhatsapp)return Padding(
      padding:const EdgeInsets.symmetric(vertical:6),
      child:Text('لا توجد وسيلة تواصل صالحة',textAlign:TextAlign.center,
        style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))));
    final buttons=<Widget>[
      if(hasPhone)FilledButton.icon(
        style:FilledButton.styleFrom(minimumSize:const Size(0,44),
          padding:const EdgeInsets.symmetric(horizontal:9,vertical:9)),
        onPressed:()=>contact(context,'+$phone',false,technician:tech),
        icon:const Icon(Icons.call_rounded,size:19),
        label:Text(detail?'اتصال الآن':'اتصال',textAlign:TextAlign.center)),
      if(hasWhatsapp)FilledButton.icon(
        style:FilledButton.styleFrom(backgroundColor:const Color(0xFF197746),
          foregroundColor:Colors.white,minimumSize:const Size(0,44),
          padding:const EdgeInsets.symmetric(horizontal:9,vertical:9)),
        onPressed:()=>contact(context,'+$whatsapp',true,technician:tech),
        icon:const Icon(Icons.chat_outlined,size:19),label:const Text('واتساب',textAlign:TextAlign.center)),
    ];
    return LayoutBuilder(builder:(context,box){
      if(buttons.length==1)return SizedBox(width:double.infinity,child:buttons.first);
      if(box.maxWidth<260||MediaQuery.textScalerOf(context).scale(DirectoryUi.body)>19){
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,
          children:[buttons.first,const SizedBox(height:6),buttons.last]);
      }
      return Row(children:[Expanded(child:buttons.first),const SizedBox(width:8),Expanded(child:buttons.last)]);
    });
  }
}
class TechnicianCard extends StatelessWidget {
  final Technician tech;
  final String category;
  final bool saved,showCategory;
  final VoidCallback onFavorite,onDetail;
  const TechnicianCard({super.key,required this.tech,required this.category,required this.saved,required this.onFavorite,required this.onDetail,this.showCategory=true});
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    final description=tech.description.trim();
    final location=showCategory
      ?[tech.province,tech.area].where((s)=>s.trim().isNotEmpty).join(' • ')
      :(northBasraArea(tech.area)??(tech.area.trim().isEmpty?tech.province:tech.area));
    void openDetail(){
      FocusManager.instance.primaryFocus?.unfocus();
      onDetail();
    }
    return Container(
      margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(11),
      decoration:panelDecoration(context,radius:DirectoryUi.panelRadius).copyWith(
        border:Border.all(color:tech.featured?accentColor(context).withOpacity(.65):borderColor(context),
          width:tech.featured?1.3:1)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(crossAxisAlignment:showCategory?CrossAxisAlignment.start:CrossAxisAlignment.center,children:[
          Expanded(child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(12),
            clipBehavior:Clip.antiAlias,child:InkWell(onTap:openDetail,child:Padding(padding:const EdgeInsets.symmetric(vertical:2),child:Row(
                crossAxisAlignment:CrossAxisAlignment.center,children:[
                  Avatar(tech:tech,size:56),const SizedBox(width:9),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(tech.name,style:theme.textTheme.titleMedium?.copyWith(
                      fontWeight:FontWeight.w700,fontSize:DirectoryUi.title),maxLines:2,overflow:TextOverflow.ellipsis),
                    if(showCategory)...[
                      const SizedBox(height:2),
                      Text(category,style:TextStyle(color:accentColor(context),fontSize:DirectoryUi.small,fontWeight:FontWeight.w600),
                        maxLines:2,overflow:TextOverflow.ellipsis),
                    ],
                    if(location.isNotEmpty)...[
                      const SizedBox(height:3),
                      Row(children:[
                        Icon(Icons.location_on_outlined,color:subtleText(context),size:15),
                        const SizedBox(width:3),Expanded(child:Text(location,
                          style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context)),
                          maxLines:2,overflow:TextOverflow.ellipsis)),
                      ]),
                    ],
                    if(tech.featured)...[const SizedBox(height:4),const FeaturedTechnicianBadge()],
                    if(showCategory)...[
                      const SizedBox(height:4),
                      Row(children:[
                        Flexible(child:Text('عرض التفاصيل',style:theme.textTheme.bodySmall?.copyWith(
                          color:accentColor(context),fontWeight:FontWeight.w700))),
                        Icon(Icons.chevron_left_rounded,size:17,color:accentColor(context)),
                      ]),
                    ],
                  ])),
                ],
              ))))),
          const SizedBox(width:4),
          Material(color:showCategory?theme.scaffoldBackgroundColor:Colors.transparent,shape:const CircleBorder(),
            child:IconButton(tooltip:saved?'إزالة من المفضلة':'حفظ في المفضلة',onPressed:onFavorite,
              icon:Icon(saved?Icons.favorite_rounded:Icons.favorite_border_rounded,
                size:DirectoryUi.icon,color:saved?const Color(0xFFBF605A):subtleText(context)))),
        ]),
        if(description.isNotEmpty)...[
          const SizedBox(height:7),
          Text(description,maxLines:showCategory?2:1,overflow:TextOverflow.ellipsis,
            style:theme.textTheme.bodySmall?.copyWith(color:subtleText(context))),
        ],
        if(!showCategory)Align(
          alignment:AlignmentDirectional.centerStart,
          child:TextButton(
            onPressed:openDetail,
            style:TextButton.styleFrom(
              foregroundColor:accentColor(context),minimumSize:const Size(0,36),
              padding:const EdgeInsets.symmetric(horizontal:0,vertical:5),
              tapTargetSize:MaterialTapTargetSize.shrinkWrap),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Flexible(child:Text('عرض الملف والأعمال',style:theme.textTheme.bodySmall?.copyWith(
                color:accentColor(context),fontWeight:FontWeight.w700))),
              Icon(Icons.chevron_left_rounded,size:17,color:accentColor(context)),
            ]),
          ),
        ),
        if(tech.demo)Padding(padding:const EdgeInsets.only(top:4),child:Text('بيانات تجريبية',style:theme.textTheme.labelSmall)),
        const SizedBox(height:8),Divider(height:1,color:borderColor(context)),const SizedBox(height:8),
        TechnicianContactActions(tech:tech),
      ]),
    );
  }
}
Future<void> contact(BuildContext context,String raw,bool whatsapp,{Technician? technician}) async {
  final international=normalizedContactPhone(raw);
  if(international==null){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('رقم التواصل غير صالح.')));
    return;
  }
  final uri=whatsapp?Uri.https('wa.me','/$international'):Uri(scheme:'tel',path:'+$international');
  if(technician!=null&&!technician.demo)
    AppAnalytics.record(whatsapp?'whatsapp_click':'phone_click',technician.id,immediate:true);
  try{
    if(!await launchUrl(uri,mode:LaunchMode.externalApplication))throw Exception();
  }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر فتح تطبيق التواصل.')));}
}
// Only administrator-published, HTTPS work images are rendered.
class PortfolioGallery extends StatelessWidget {
  final List<String> images;
  const PortfolioGallery({super.key,required this.images});
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(14),decoration:panelDecoration(context,radius:20),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Icon(Icons.photo_library_outlined,color:accentColor(context),size:22),const SizedBox(width:8),
        Expanded(child:Text('معرض الأعمال',style:Theme.of(context).textTheme.titleMedium)),
        Text(images.length==1?'صورة واحدة':'${images.length} صور',style:Theme.of(context).textTheme.bodySmall?.copyWith(color:subtleText(context))),
      ]),const SizedBox(height:12),
      LayoutBuilder(builder:(context,constraints)=>GridView.builder(
        padding:EdgeInsets.zero,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
        gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:constraints.maxWidth>=600?3:2,crossAxisSpacing:8,mainAxisSpacing:8,childAspectRatio:1.24,
        ),itemCount:images.length,itemBuilder:(context,index)=>Material(
          color:accentWash(context),clipBehavior:Clip.antiAlias,borderRadius:BorderRadius.circular(13),
          child:InkWell(onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>PortfolioViewer(images:images,initialIndex:index),
          )),child:Semantics(button:true,label:'عرض صورة العمل ${index+1}',child:Stack(fit:StackFit.expand,children:[
            PortfolioImage(url:images[index],fit:BoxFit.cover,thumbnail:true),
            PositionedDirectional(bottom:6,end:6,child:Container(
              padding:const EdgeInsets.all(5),decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(8)),
              child:const Icon(Icons.zoom_out_map_rounded,color:Colors.white,size:16),
            )),
          ]))),
        ),
      )),
    ]),
  );
}
class PortfolioImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final bool thumbnail;
  const PortfolioImage({super.key,required this.url,this.fit=BoxFit.contain,this.thumbnail=false});
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box)=>CachedNetworkImage(
    imageUrl:url,fit:fit,
    memCacheWidth:thumbnail?mediaDecodeWidth(context,box.maxWidth,min:192,max:640):2048,
    fadeInDuration:MediaQuery.of(context).disableAnimations?Duration.zero:const Duration(milliseconds:120),
    placeholder:(context,_)=>Center(child:SizedBox(
      width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:thumbnail?accentColor(context):Colors.white70),
    )),
    errorWidget:(_,__,___)=>Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Icon(Icons.broken_image_outlined,color:thumbnail?subtleText(context):Colors.white70,size:28),
      const SizedBox(height:4),Text('الصورة غير متاحة',style:TextStyle(color:thumbnail?subtleText(context):Colors.white70,fontSize:12)),
    ])),
  ));
}
class PortfolioViewer extends StatefulWidget {
  final List<String> images;
  final int initialIndex;
  const PortfolioViewer({super.key,required this.images,required this.initialIndex});
  @override State<PortfolioViewer> createState()=>_PortfolioViewerState();
}
class _PortfolioViewerState extends State<PortfolioViewer>{
  late final PageController controller;
  late int current;
  @override void initState(){super.initState();current=widget.initialIndex;controller=PageController(initialPage:current);}
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xFF101211),
    appBar:AppBar(backgroundColor:const Color(0xFF101211),foregroundColor:Colors.white,
      title:Text('معرض الأعمال • ${current+1}/${widget.images.length}')),
    body:SafeArea(child:Column(children:[
      Expanded(child:PageView.builder(controller:controller,itemCount:widget.images.length,
        onPageChanged:(v)=>setState(()=>current=v),itemBuilder:(context,index)=>InteractiveViewer(
          key:ValueKey(index),minScale:1,maxScale:4,child:Center(child:PortfolioImage(url:widget.images[index])),
        ),
      )),
      Padding(padding:const EdgeInsets.fromLTRB(12,4,12,16),child:Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        IconButton(tooltip:'الصورة السابقة',color:Colors.white,disabledColor:Colors.white24,
          onPressed:current>0?()=>controller.previousPage(duration:const Duration(milliseconds:220),curve:Curves.easeOut):null,
          icon:const Icon(Icons.chevron_right_rounded)),
        Text('${current+1} / ${widget.images.length}',style:const TextStyle(color:Colors.white)),
        IconButton(tooltip:'الصورة التالية',color:Colors.white,disabledColor:Colors.white24,
          onPressed:current+1<widget.images.length?()=>controller.nextPage(duration:const Duration(milliseconds:220),curve:Curves.easeOut):null,
          icon:const Icon(Icons.chevron_left_rounded)),
      ])),
    ])),
  );
}

// Compact, adaptive detail header. The customer's direct contact actions remain
// in the persistent bottom bar; only the visual arrangement is changed.
class CompactTechnicianProfile extends StatelessWidget {
  final Technician tech;
  final String category;
  const CompactTechnicianProfile({super.key,required this.tech,required this.category});
  Widget _meta(BuildContext context,IconData icon,String value)=>Row(
    crossAxisAlignment:CrossAxisAlignment.center,children:[
      Icon(icon,color:accentColor(context),size:17),const SizedBox(width:5),
      Expanded(child:Text(value,style:Theme.of(context).textTheme.bodySmall?.copyWith(
        color:Theme.of(context).colorScheme.onSurface,fontWeight:FontWeight.w600))),
    ],
  );
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    final location=[tech.province,tech.area].where((s)=>s.trim().isNotEmpty).join(' · ');
    return Container(
      padding:const EdgeInsets.all(14),
      decoration:panelDecoration(context,radius:20),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
          ClipOval(child:Avatar(tech:tech,size:58)),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(tech.name,style:theme.textTheme.titleLarge?.copyWith(
              fontSize:20,fontWeight:FontWeight.w600,height:1.35)),
            if(tech.featured)...[
              const SizedBox(height:5),const FeaturedTechnicianBadge(),
            ],
          ])),
        ]),
        const SizedBox(height:11),
        Divider(height:1,color:borderColor(context)),
        const SizedBox(height:11),
        LayoutBuilder(builder:(context,constraints){
          final service=_meta(context,Icons.handyman_rounded,category);
          if(location.isEmpty)return service;
          final area=_meta(context,Icons.location_on_outlined,location);
          // Keep the specialization and location side by side on regular
          // screens, but reflow naturally on narrow or large-text screens.
          if(constraints.maxWidth<250||MediaQuery.textScalerOf(context).scale(13)>18){
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              service,const SizedBox(height:7),area,
            ]);
          }
          return Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
            Expanded(child:service),
            Container(width:1,height:23,margin:const EdgeInsets.symmetric(horizontal:9),
              color:borderColor(context)),
            Expanded(child:area),
          ]);
        }),
        if(tech.featured)...[
          const SizedBox(height:9),
          Text('الظهور المميز لا يعني توثيق الفني أو ضمان جودة عمله.',
            textAlign:TextAlign.center,style:theme.textTheme.bodySmall?.copyWith(
              color:subtleText(context),fontSize:11.5,height:1.45)),
        ],
      ]),
    );
  }
}

// Display the two real administrator-provided fields in a single panel.
// Hide empty sections (including whitespace-only values), never inject examples.
class TechnicianWorkPanel extends StatelessWidget {
  final String description,details;
  const TechnicianWorkPanel({super.key,required this.description,required this.details});
  Widget _section(BuildContext context,String title,String body,IconData icon)=>Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Icon(icon,color:accentColor(context),size:20),const SizedBox(width:8),
        Expanded(child:Text(title,style:Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight:FontWeight.w700))),
      ]),
      const SizedBox(height:6),
      Text(body,style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:subtleText(context))),
    ],
  );
  @override Widget build(BuildContext context){
    final about=description.trim(),work=details.trim();
    if(about.isEmpty&&work.isEmpty)return const SizedBox.shrink();
    return Container(
      padding:const EdgeInsets.all(14),decoration:panelDecoration(context,radius:20),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(about.isNotEmpty)_section(context,'نبذة عن العمل',about,Icons.info_outline_rounded),
        if(about.isNotEmpty&&work.isNotEmpty)...[
          const SizedBox(height:12),Divider(height:1,color:borderColor(context)),
          const SizedBox(height:12),
        ],
        if(work.isNotEmpty)_section(context,'تفاصيل العمل',work,Icons.assignment_outlined),
      ]),
    );
  }
}

class TechnicianDetail extends StatefulWidget {
  final Technician tech;
  final ValueNotifier<DirectorySnapshot?> directory;
  final String category;
  final bool Function() isFavorite;
  final VoidCallback onFavorite;
  const TechnicianDetail({super.key,required this.tech,required this.directory,required this.category,required this.isFavorite,required this.onFavorite});
  @override State<TechnicianDetail> createState()=>_TechnicianDetailState();
}
class _TechnicianDetailState extends State<TechnicianDetail>{
  bool _reportBusy=false;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!widget.tech.demo&&widget.directory.value?.technician(widget.tech.id)!=null)
        AppAnalytics.record('tech_view',widget.tech.id);
    });
  }
  Future<void> report() async{
    if(_reportBusy||widget.tech.demo||!Directory.configured||widget.directory.value?.technician(widget.tech.id)==null)return;
    setState(()=>_reportBusy=true);
    try{
    String reason='رقم هاتف غير صحيح';
    final answer=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
      title:const Text('الإبلاغ عن معلومات غير صحيحة'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final v in ['رقم هاتف غير صحيح','الفني لا يقدم الخدمة','معلومات المنطقة خاطئة','معلومات أخرى'])
          RadioListTile<String>(value:v,groupValue:reason,title:Text(v),onChanged:(s)=>update(()=>reason=s??reason)),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,reason),child:const Text('إرسال'))],
    )));
    if(answer==null||widget.directory.value?.technician(widget.tech.id)==null)return;
    try{await Directory.report(widget.tech.id,answer);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم إرسال البلاغ للمراجعة.')));}
    catch(e){if(e is! DirectoryRateLimited)AppHealth.record('report_send');if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is DirectoryRateLimited?'تم بلوغ حد البلاغات. حاول بعد دقيقة.':'لم يرسل البلاغ. حاول لاحقاً.')));}
    }finally{if(mounted)setState(()=>_reportBusy=false);}
  }
  @override Widget build(BuildContext context)=>ValueListenableBuilder<DirectorySnapshot?>(
    valueListenable:widget.directory,builder:(context,snapshot,_){
    final t=snapshot?.technician(widget.tech.id);
    if(t==null)return Scaffold(appBar:AppBar(title:const Text('تفاصيل الفني')),
      body:const Center(child:EmptyState(text:'هذا الفني غير متاح حالياً.')));
    final category=snapshot?.index.category(t.categoryId)?.name??widget.category;
    return Scaffold(
      appBar:AppBar(title:const Text('تفاصيل الفني'),actions:[
        IconButton(tooltip:'المفضلة',onPressed:(){widget.onFavorite();setState((){});},
          icon:Icon(widget.isFavorite()?Icons.favorite_rounded:Icons.favorite_border_rounded,
            color:widget.isFavorite()?const Color(0xFFBF605A):null)),
        Builder(builder:(buttonContext)=>IconButton(tooltip:'مشاركة',onPressed:(){
          final box=buttonContext.findRenderObject() as RenderBox?;
          Share.share('KHIDMATAK\n${t.name}\n$category\n${t.province} - ${t.area}\n${t.description}${t.phone==null?'':'\n${t.phone}'}',
            sharePositionOrigin:box==null?null:box.localToGlobal(Offset.zero)&box.size);
        },icon:const Icon(Icons.share_outlined))),
      ]),
      body:DirectoryContent(child:ListView(padding:const EdgeInsets.fromLTRB(16,6,16,20),children:[
        if(t.demo)const DemoNotice(),
        CachedDirectoryNotice(snapshot:snapshot),
        CompactTechnicianProfile(tech:t,category:category),
        const SizedBox(height:12),
        if(t.description.trim().isNotEmpty||t.details.trim().isNotEmpty)...[
          TechnicianWorkPanel(description:t.description,details:t.details),
          const SizedBox(height:12),
        ],
        if(t.portfolio.isNotEmpty)...[PortfolioGallery(images:t.portfolio),const SizedBox(height:12)],
        const SizedBox(height:6),
        TextButton.icon(onPressed:_reportBusy||t.demo||!Directory.configured?null:report,
          icon:const Icon(Icons.flag_outlined,size:17),label:const Text('الإبلاغ عن معلومات خاطئة')),
      ])),
      bottomNavigationBar:SafeArea(top:false,child:Container(
        padding:const EdgeInsets.fromLTRB(16,10,16,12),decoration:BoxDecoration(
          color:Theme.of(context).cardColor,border:Border(top:BorderSide(color:borderColor(context)))),
        child:DirectoryContent(child:TechnicianContactActions(tech:t,detail:true)),
      )),
    );
  });
}
