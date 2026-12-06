const {expandPage}=require("../portable/lib/pbo-runtime.cjs");
const {parseData}=require('./lib/sqf-data.cjs');
function readVisuals(entries,unpack) {
    const files=new Map(entries.map(e=>[e.name.toLowerCase(),e]));
    const json=name=>{
        const raw=expandPage(unpack(files.get(name))).toString("utf8");
        return parseData(raw);
    };
    const ids=new Map(),last=new Map(),falls=[],live=new Map();
    const chunks=[...files.keys()].filter(n=>/^replay\\chunks\\\d+\.sqf$/.test(n)).length;
    let pool;
    function apply(id,t,v) {
        if(!ids.has(id)||!Array.isArray(v)||v.length<23)return;
        const anim=String(v[4]).toLowerCase(),down=v[0]&&(v[5]===true||v[2]==="INCAPACITATED"),old=last.get(id),mounted=v[10]>=0;
        let fall=live.get(id);
        if(fall&&(!down||mounted||!v[0])){fall.end=t;live.delete(id);fall=null}
        if(!v[0] && old?.alive && !old.down && !old.mounted && !mounted){
            falls.push({id,start:t,end:t+900,from:old.anim,stance:old.stance,clips:[],death:true});
        }
        if(down&&!mounted&&old&&old.alive&&!old.down&&!old.mounted){
            fall={id,name:ids.get(id),start:t,end:Infinity,from:old.anim,stance:old.stance,clips:[]};
            live.set(id,fall);falls.push(fall)
        }
        if(fall&&fall.clips.at(-1)?.[1]!==anim)fall.clips.push([t,anim]);
        if(old && old.alive && v[0] && old.down && !down && !mounted){
            falls.push({id,start:t,end:t+700,from:old.anim,stance:old.stance,clips:[[t,anim]],recovery:true});
        }
        last.set(id,{down,alive:v[0],mounted,anim,stance:v[3]});
    }
    for(let i=0;i<chunks;i++){
        if(i%16===0)pool=json('replay\\state-blocks\\pool'+Math.floor(i/16)+'.sqf');
        const p=json('replay\\chunks\\'+i+'.sqf'),raw=json('replay\\state-blocks\\'+i+'.sqf');
        const runs=raw[0]===362?raw[2]:raw,refs=new Map();
        for(const [first,rows] of runs)rows.forEach((r,j)=>{const v=typeof r==='number'?pool[r]:r;if(v?.[0]===false)refs.set(first+j,v[1])});
        const reg=r=>{if(r[5]===0)ids.set(r[2],r[4])};
        for(const [id,def,m,refs0] of p[3]){reg(def);if(!last.has(id))apply(id,p[2],refs.get(refs0[0]))}
        const ev=p[6][0]==='F362'?p[6][2].map(r=>r[1]):p[6];
        for(const [,r] of ev){const [tag,t,id]=r;if(tag==='e')reg(r);
          if(tag==='s'&&r[3]===0)apply(id,t,refs.get(r[4]));
          if(tag==='k'||(tag==='a'&&!r[3])){
            const old=last.get(id),f=live.get(id);if(f)f.end=t;live.delete(id);
            if(old?.alive&&!old.down&&!old.mounted){falls.push({id,start:t,end:t+900,from:old.anim,stance:old.stance,clips:[],death:true});}
            if(old)last.set(id,{...old,alive:false});
          }
          if(tag==='g'){const f=live.get(id);if(f)f.end=t;live.delete(id);last.delete(id)}
        }
    }
    return falls
}
module.exports=readVisuals;
