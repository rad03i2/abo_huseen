import test from 'node:test';
import assert from 'node:assert/strict';
import { receiptPage } from '../supabase/functions/sijil/view.mjs';
test('Receipts are per project and per worker, including batch days, older versions and requests',()=>{
 const db={projects:[{id:'p',members:['a','b']},{id:'q',members:['b']}],
 audit:Array.from({length:42},(_,i)=>({id:'g'+i,version:i+1,project:i===41?'q':'p',action:i===40?'requestAdvance':'saveAttendanceBatch',actor:'secret',before:'secret'})),
 entries:[{group:'g39',project:'p',kind:'attendance',worker:'a',amount:12,method:'secret',note:'secret'}, {group:'g39',project:'p',worker:'b',kind:'attendance',amount:21},{group:'g39',project:'q',worker:'a',amount:99}],
 requests:[{project:'p',version:41,worker:'a',amount:30}]};
 const m=receiptPage(db,{},'p');
 assert.equal(m.items.length,40);assert.equal(m.more,true);assert.equal(m.items[1].lines.length,2);
 assert.deepEqual(receiptPage(db,{},'p',m.items.at(-1).version).items.map(r=>r.version),[1]);
 const a=receiptPage(db,{worker:'a'},'p');
 assert.deepEqual(a.items.map(r=>r.version),[41,40]);
 assert.equal(a.items[1].lines[0].amount,12);assert.equal(a.items[1].lines.length,1);
 assert(!JSON.stringify(a).includes('secret'));
 assert.equal(receiptPage(db,{worker:'b'},'p').items.length,1);
 assert.throws(()=>receiptPage(db,{worker:'a'},'q'));
 assert.throws(()=>receiptPage(db,{supervisor:true,sites:['q']},'p'));
});
