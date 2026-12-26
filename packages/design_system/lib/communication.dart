part of 'design_system.dart';

Widget countButton(String label,IconData icon,int count,VoidCallback run) => Semantics(
  label: '$label، $count غير مقروء',button:true,
  child: Stack(clipBehavior:Clip.none,children:[
    iconButton(label,icon,run),
    if(count>0) Positioned(top:0,right:0,child:IgnorePointer(child:Container(
      padding:const EdgeInsets.symmetric(horizontal:5,vertical:2),
      constraints:const BoxConstraints(minWidth:19),
      decoration:BoxDecoration(color:red,borderRadius:radius(12),border:Border.all(color:Colors.white,width:1.5)),
      child:Text(count>99?'99+':'$count',textAlign:TextAlign.center,style:font(10,FontWeight.w700,Colors.white)),
    ))),
  ]),
);
void openCommunication(BuildContext c,Session s,bool chat) {
  if(demo){message(c,'هذه الميزة متاحة في النسخة السحابية');return;}
  Navigator.push(c,MaterialPageRoute(builder:(_)=>_Communication(s,chat,s.project['id']?.toString()??'')));
}
class _Communication extends StatefulWidget {
  const _Communication(this.s,this.chat,this.project);
  final Session s; final bool chat; final String project;
  @override State<_Communication> createState()=>_CommunicationState();
}
class _CommunicationState extends State<_Communication> {
  final text=TextEditingController();
  final scrollController=ScrollController();
  final older=<RowData>[];
  bool busy=false,loading=true,marking=false,more=true;
  String? error,pendingKey,pendingText;
  int marked=0;
  Session get s=>widget.s;
  bool get chat=>widget.chat;
  bool get valid=>s.active&&s.project['id']==widget.project;
  String get listKey=>chat?'messages':'notices';
  List<RowData> get items {
    final by=<int,RowData>{};
    for(final e in [...older,...rows(s.communication[listKey])]) { if(e['seq'] is num) by[(e['seq'] as num).toInt()]=e; }
    return by.values.toList()..sort((a,b)=>(b['seq'] as num).compareTo(a['seq'] as num));
  }
  @override void initState(){super.initState();s.addListener(changed);unawaited(load());}
  @override void dispose(){s.removeListener(changed);text.dispose();scrollController.dispose();super.dispose();}
  void changed(){
    if(!mounted)return;
    setState((){});
    if(valid&&chat)WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)unawaited(mark());});
  }
  Future<void> load() async {
    try {await s.commAction('comm',projectId:widget.project); if(mounted){setState((){loading=false;error=null;});if(chat)unawaited(mark());}}
    catch(e){if(mounted)setState((){loading=false;error=e is String?e:'تعذر الاتصال';});}
  }
  Future<void> mark() async {
    if(!valid||marking||items.isEmpty)return;
    final through=(items.first['seq'] as num).toInt();
    if(through<=marked)return;
    marking=true;
    try{await s.commAction(chat?'chatRead':'commRead',projectId:widget.project,args:{'through':through});marked=through;}
    catch(e){if(mounted&&!chat)message(context,'تعذر تعليم الإشعارات كمقروءة');}
    finally{marking=false;if(mounted)setState((){});}
  }
  Future<void> loadOlder() async {
    if(busy||items.isEmpty)return;
    setState(()=>busy=true);
    try{
      final r=await s.commAction('comm',projectId:widget.project,args:{(chat?'beforeMessage':'beforeNotice'):items.last['seq']});
      final page=rows(r[listKey]);
      if(mounted)setState((){older.addAll(page);more=page.length==60;});
    }catch(e){if(mounted)message(context,'تعذر تحميل السابق');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> send() async {
    final msg=text.text.trim();
    if(busy||msg.isEmpty||!valid)return;
    if(msg.length>2000){message(context,'الرسالة طويلة جداً');return;}
    if(pendingText!=msg){pendingText=msg;pendingKey=operationId();}
    setState(()=>busy=true);
    try{
      await s.commAction('chatSend',projectId:widget.project,args:{'message':msg,'key':pendingKey});
      if(!mounted)return;
      text.clear();pendingKey=null;pendingText=null;
      if(scrollController.hasClients)scrollController.animateTo(0,duration:const Duration(milliseconds:220),curve:Curves.easeOut);
      unawaited(mark());
    }catch(e){if(mounted)message(context,e is String?e:'تعذر الإرسال • حاول مرة أخرى');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget avatar(RowData e)=>s.communication['photos']?[e['portraitKey']]!=null
      ? profilePhoto(s.communication['photos'][e['portraitKey']],43)
      : e['manager']==true
      ? Container(width:43,height:43,decoration:BoxDecoration(color:const Color(0xffdce8e6),borderRadius:radius(14)),child:art('role_manager',41))
      : workerAvatar(e,43);
  Widget bubble(RowData e){
    final mine=e['mine']==true;
    return Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(
      textDirection:mine?TextDirection.ltr:TextDirection.rtl,
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[avatar(e),const SizedBox(width:9),Flexible(child:Container(
        constraints:const BoxConstraints(maxWidth:460),
        padding:const EdgeInsets.fromLTRB(13,9,13,10),
        decoration:BoxDecoration(color:mine?const Color(0xffe2f4ef):Colors.white,borderRadius:radius(18),border:Border.all(color:line)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:6,crossAxisAlignment:WrapCrossAlignment.center,children:[
            Text('${e['name']??''}${mine?' (أنت)':''}',style:font(14,FontWeight.w700,teal)),if(e['manager']==true)badge(e['supervisor']==true?'مشرف':'المدير'),
          ]),
          const SizedBox(height:4),
          SelectableText('${e['message']??''}',style:font(16,FontWeight.w500)),
          const SizedBox(height:5),Align(alignment:AlignmentDirectional.centerEnd,child:sub(stamp('${e['created']}'))),
        ]),
      ))],
    ));
  }
  Widget notice(RowData e){
    final read=e['read']==true||((e['seq'] as num).toInt()<=marked);
    return InkWell(enableFeedback:false,borderRadius:radius(18),onTap:clicked(() async {
      if(!read) {
        try{await s.commAction('commRead',projectId:widget.project,args:{'seq':e['seq']});if(mounted)setState(()=>e['read']=true);}
        catch(_){if(mounted)message(context,'تعذر حفظ حالة القراءة');}
      }
      if(mounted) await showDialog<void>(context:context,builder:(x)=>AlertDialog(
        title:strong('${e['title']}'),content:SingleChildScrollView(child:Text(s.hidden&&e['kind']!='chat'?'المبالغ مخفية':'${e['body']}')),
        actions:[link('إغلاق',()=>Navigator.pop(x))]));
    }),child:Container(margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(15),
      decoration:BoxDecoration(color:read?Colors.white:const Color(0xffebf7f4),borderRadius:radius(18),border:Border.all(color:read?line:const Color(0xffb9dad4))),
      child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        art(e['kind']=='chat'?'clipboard':e['kind']=='payment'?'money_bag':e['kind']=='attendance'?'spiral_calendar':'receipt',40),
        const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          strong('${e['title']}'),small,Text(s.hidden&&e['kind']!='chat'?'المبالغ مخفية': '${e['body']}',style:font(15)),small,sub(stamp('${e['created']}')),
        ])),if(!read)Container(width:9,height:9,decoration:const BoxDecoration(color:teal,shape:BoxShape.circle))
      ])));
  }
  @override Widget build(BuildContext c) {
    final all=items;
    return Scaffold(
      appBar:AppBar(leading:iconButton('رجوع',FluentIcons.arrow_right_24_regular,()=>Navigator.pop(c)),
        title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(chat?'مجموعة المشروع':'الإشعارات'),Text('${s.project['name']??''}${chat?' • ${s.communication['memberCount']??0} أعضاء':''}',style:font(12,FontWeight.w500,muted))]),
        actions:[if(!chat)iconButton('تعليم الكل كمقروء',Icons.done_all_rounded,()=>unawaited(mark())),iconButton('تحديث',Icons.refresh_rounded,()=>unawaited(load()))]),
      body:SafeArea(child:!valid?Center(child:sub('تغيّر المشروع أو الحساب')):Column(children:[
        if(loading)const LinearProgressIndicator(),
        if(error!=null)Padding(padding:const EdgeInsets.all(14),child:Text(error!,style:font(14,FontWeight.w500,red))),
        Expanded(child:all.isEmpty&&!loading?Center(child:empty(chat?'ابدأ المحادثة مع فريقك':'لا توجد إشعارات جديدة')):ListView.builder(
          controller:scrollController,reverse:chat,padding:const EdgeInsets.all(13),
          itemCount:all.length+(more&&all.length>=60?1:0),
          itemBuilder:(_,i)=>i==all.length?button(busy?'جارٍ التحميل…':'تحميل الأقدم',busy?null:loadOlder,outline:true):(chat?bubble(all[i]):notice(all[i])),
        )),
        if(chat)Material(color:Colors.white,elevation:3,child:Padding(padding:const EdgeInsets.fromLTRB(12,8,12,8),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          Expanded(child:TextField(controller:text,minLines:1,maxLines:4,maxLength:2000,enabled:!busy,decoration:InputDecoration(hintText:'اكتب رسالة للفريق…',counterText:''))),
          const SizedBox(width:8),IconButton.filled(tooltip:'إرسال الرسالة',style:IconButton.styleFrom(backgroundColor:teal,enableFeedback:false),onPressed:busy?null:clicked(send),icon:busy?const SizedBox.square(dimension:20,child:CircularProgressIndicator(strokeWidth:2,color:Colors.white)):const Icon(Icons.send_rounded)),
        ]))),
      ])),
    );
  }
}
