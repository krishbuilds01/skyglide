// Mock pages for bench/: a YouTube-like flow, a tricky form, a click grid.
// Served by bench.js on localhost; no network, no real accounts.
const page = (title, body, script = '') => `<!doctype html><meta charset=utf-8><title>${title}</title>
<style>body{font-family:sans-serif;margin:24px}button,a{font-size:16px;margin:6px}
input{display:block;margin:8px 0;padding:8px;width:320px}</style>${body}
<script>${script}</script>`;

const results = page('lofi beats - YouTube', `
  <input aria-label="Search" value="lofi beats">
  <div><a href="/watch">lofi hip hop radio — beats to relax to</a></div>
  <div><a href="/watch2">lofi hip hop radio — beats to sleep to</a></div>
  <button>Filters</button>`);

const watch = page('lofi hip hop radio - YouTube', `
  <h1>lofi hip hop radio — beats to relax to</h1>
  <button id="like" aria-pressed="false">Like</button>
  <button>Unlike</button><button>Share</button><button>Save</button>
  <button style="display:none">Like this video</button>
  <div style="height:600px"></div>
  <button id="add">Add a comment</button>
  <div id="box" hidden><input aria-label="Add a comment" placeholder="Add a comment">
  <button id="post">Comment</button></div>
  <div id="comments"></div>`, `
  like.onclick=()=>{const on=like.getAttribute('aria-pressed')==='true';
    like.setAttribute('aria-pressed',String(!on));like.textContent=on?'Like':'Liked';};
  add.onclick=()=>{box.hidden=false;box.querySelector('input').focus();};
  post.onclick=()=>{post.disabled=true;setTimeout(()=>{
    const d=document.createElement('div');d.className='comment';
    d.textContent=box.querySelector('input').value;comments.append(d);
    post.disabled=false;},120);};`);

const form = page('Sign up', `
  <input aria-label="Email" style="display:none" id="hiddenEmail">
  <label for="em">Email address</label><input id="em" type="email">
  <label for="nm">Full name</label><input id="nm">
  <label for="pw">Password</label><input id="pw" type="password">
  <button disabled>Submit</button><button id="real">Submit</button>
  <button>Save draft</button><button>Save</button>
  <div id="done"></div>`, `
  let state={};
  nm.addEventListener('input',e=>{state.name=e.target.value;});
  real.onclick=()=>{done.textContent='submitted '+em.value+' '+state.name;};`);

let gridBtns = '';
for (let i = 1; i <= 20; i++)
  gridBtns += `<button class="t" data-n="${i}" style="width:90px;height:44px">Target ${i}</button>`;
const grid = page('Grid', `<div style="display:grid;grid-template-columns:repeat(5,110px);gap:14px">
  ${gridBtns}</div><button class="t" data-n="save1">Save</button>
  <button class="t" data-n="save2">Save</button><div id="hit"></div>`, `
  document.querySelectorAll('.t').forEach(b=>b.onclick=()=>hit.textContent=b.dataset.n);`);

// First coordinate click lands on an overlay (no-op); keyboard works.
const flaky = page('Flaky', `<div style="position:relative;width:300px;height:120px">
  <button id="go" style="width:200px;height:60px">Publish</button>
  <div id="cover" style="position:absolute;inset:0;background:rgba(0,0,0,.05)"></div></div>
  <div id="out"></div>`, `
  go.onclick=()=>out.textContent='published';
  cover.onclick=()=>{out.dataset.taps=(+out.dataset.taps||0)+1;};`);

module.exports = { '/results': results, '/watch': watch, '/watch2': watch,
  '/form': form, '/grid': grid, '/flaky': flaky };
