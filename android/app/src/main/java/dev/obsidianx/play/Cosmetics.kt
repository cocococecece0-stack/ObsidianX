package dev.obsidianx.play

internal val accessories=listOf("None","Cap","Crown","Wings","Crystal")
internal fun accessory(name:String,box:(Int,Int,Int,Int,Int,Int,Int)->Unit){
    val violet=0xff843cea.toInt()
    val gold=0xffffbe29.toInt()
    when(name){
        "Cap"->{box(-5,-2,10,3,10,0,violet);box(-4,0,8,1,4,6,0xffea3268.toInt())}
        "Crown"->{box(-5,-1,10,2,10,0,gold);for(x in listOf(-5,-1,3))box(x,-3,2,2,2,4,gold)}
        "Wings"->for(i in 0..3)for(side in listOf(-1,1))box(if(side>0)4+i*2 else -6-i*2,10-i,2,12-i*2,2,-4,if(i%2==0)violet else 0xffda76ff.toInt())
        "Crystal"->{box(-2,-7,4,3,4,0,0xff4feaff.toInt());box(-1,-4,2,1,2,0,violet)}
    }
}
